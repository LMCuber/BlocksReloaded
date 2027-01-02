local Vec3 = require("src.libs.vec3")
local mmath = require("src.libs.mmath")
-- 
local commons = require("src.libs.commons")

local Model = {}
Model.__index = Model

-- MODEL
function Model:new(kwargs)
    local obj = setmetatable({}, self)

    -- mandatory arguments
    obj.obj_path = kwargs.obj_path
    obj.center = kwargs.center
    obj.ortho_size = 12

    -- optional arguments
    obj.angle = kwargs.angle or Vec3:new(0.0, 0.0, 0.0)
    obj.avel = kwargs.avel or Vec3:new(2.0, 2.0, 2.0)

    -- scale factor applied at render time (after normalization).
    -- defaults to ortho_size so normalized (unit-sphere) models scale
    -- naturally with the orthographic view extent.
    obj.scale = kwargs.scale or obj.ortho_size

    obj:update(1)
    obj.points = kwargs.color or nil
    obj.kwargs = kwargs

    -- mesh attributes
    obj.materials = {}
    obj:load_obj()

    return obj
end

function Model:load_mtl(mtl_file)
    -- derive the file path to the material path relative to the object path
    local obj_path = commons.split(self.obj_path, "/")
    obj_path[#obj_path] = mtl_file
    local mtl_path = table.concat(obj_path, "/")

    self.materials[mtl_path] = {}
    local current_mtl = nil
    for line in love.filesystem.lines(mtl_path) do
        -- ignore comments
        if commons.startswith(line, "#") then
            goto continue
        end

        -- split line into args
        local args = commons.split(line, " ")

        -- capture start of new material
        if args[1] == "newmtl" then
            current_mtl = args[2]
            self.materials[mtl_path][current_mtl] = {}
        end

        -- get diffuse color
        if args[1] == "Kd" then
            local color = {
                tonumber(args[2]),
                tonumber(args[3]),
                tonumber(args[4]),
            }
            self.materials[mtl_path][current_mtl]["Kd"] = color
        end

        -- metallicness color
        if args[1] == "Pm" then
            local color = {
                tonumber(args[2]),
                tonumber(args[3]),
                tonumber(args[4]),
            }
            self.materials[mtl_path][current_mtl]["Pm"] = color
        end

        ::continue::
    end

    return mtl_path
end

function Model:load_obj()
    local unique_vertices = {}
    local vertices = {}
    local normals = {}
    local texture_uvs = {}
    local indices = {}

    -- the current indices index
    local idx = 0

    -- (current_mtl_path, current_mtl) are used to index into self.materials to get color information, etc.
    local current_mtl_path = nil
    local current_mtl = nil

    for line in love.filesystem.lines(self.obj_path) do
        -- ignore comments
        if commons.startswith(line, "#") then
            goto continue
        end

        -- split line into args
        local args = commons.split(line, " ")

        -- load material file
        if args[1] == "mtllib" then
            current_mtl_path = self:load_mtl(args[2])
        end

        -- -- select specific material from the previously loaded file
        if args[1] == "usemtl" then
            current_mtl = args[2]
        end

        -- parse vertices
        if args[1] == "v" then
            local vertex_pos = {
                tonumber(args[2]),
                -tonumber(args[3]),  -- flip y because of opengl
                tonumber(args[4]),
            }
            table.insert(unique_vertices, vertex_pos)
        end

        -- parse normals for each face
        if args[1] == "vn" then
            local normal = {
                tonumber(args[2]),
                -tonumber(args[3]),
                tonumber(args[4]),
            }
            table.insert(normals, normal)
        end

        -- parse the texture uv positions
        if args[1] == "vt" then
            local uv = {
                tonumber(args[2]),
                tonumber(args[3]),
            }
            table.insert(texture_uvs, uv)
        end

        -- parse faces
        if args[1] == "f" then
            -- create new vertices (with color and normal) made possible by indexing by the vert_index INTO the unique_vertices list
            -- then bind those new vertices together with a set of triangles (and add to the indices list)
            -- so basically all faces make their own pair of vertices with their own colors and normals
            -- (naturally vertex positions are duplicated the more faces a vertex is part of)

            -- check if a material exists
            local color = nil
            if current_mtl ~= nil then
                local diffuse = self.materials[current_mtl_path][current_mtl].Kd
                color = {diffuse[1], diffuse[2], diffuse[3], 1.0}
            else
                local diffuse = commons.rand_rgb()
                color = {diffuse[1], diffuse[2], diffuse[3], 1.0}
            end

            -- normal and texture information is stored in the faces. But we GPU doesn't
            -- know what a face is so we need to give that data
            -- to the vertices themselves. (vertices will have duplicate attributes)

            local vert_count = 0
            for i, vert_data in ipairs(args) do
                if i > 1 then
                    -- parse the face data
                    local data, vert_index, uv, normal
                    if string.find(vert_data, "//") then
                        -- no texture data, just vertex//normal
                        data = commons.split(vert_data, "//")
                        vert_index = tonumber(data[1])
                        normal = normals[tonumber(data[2])]
                        uv = {0.0, 0.0}
                    else
                        -- vertex/texture uv/normal
                        data = commons.split(vert_data, "/")
                        vert_index = tonumber(data[1])
                        uv = texture_uvs[tonumber(data[2])]
                        normal = normals[tonumber(data[3])]
                    end
                    local vertex_pos = unique_vertices[vert_index]

                    -- create a new vertex with correct vertex data
                    local vertex = {
                        vertex_pos[1], vertex_pos[2], vertex_pos[3],
                        color[1], color[2], color[3], color[4],
                        normal[1], normal[2], normal[3],
                        uv[1], uv[2]
                    }
                    table.insert(vertices, vertex)
                    vert_count = vert_count + 1
                end
            end
            -- check if we need to split face into multiple triangles
            -- smart triangulation formula invented by me
            for i = 0, vert_count - 3 do
                table.insert(indices, idx + 1)
                table.insert(indices, idx + 2 + i)
                table.insert(indices, idx + 3 + i)
            end

            -- continuation step
            idx = idx + vert_count
        end

        ::continue::
    end

    -- normalize all the vertices so every model fits inside a unit sphere,
    -- regardless of the original .obj file's scale. actual on-screen size
    -- is then controlled separately via self.scale in the model matrix.
    local max_len = 0
    for _, vertex_pos in ipairs(unique_vertices) do
        local len = math.sqrt(vertex_pos[1] ^ 2 + vertex_pos[2] ^ 2 + vertex_pos[3] ^ 2)
        if len > max_len then
            max_len = len
        end
    end

    if max_len > 0 then
        -- change the already created vertices in their final array instead of constructing this array again
        for i, vertex in ipairs(vertices) do
            vertices[i][1] = vertex[1] / max_len
            vertices[i][2] = vertex[2] / max_len
            vertices[i][3] = vertex[3] / max_len
        end
    end

    -- create the mesh object
    local vertexFormat = {
        {"VertexPosition", "float", 3},
        {"VertexColor", "float", 4},
        {"VertexNormal", "float", 3},
        {"VertexTexCoord", "float", 2},
    }
    self.mesh = love.graphics.newMesh(vertexFormat, vertices, "triangles", "static")
    self.mesh:setVertexMap(indices)
end

function Model:update(dt)
    local w, h = love.graphics.getDimensions()
    local aspect = w / h

    self.angle = self.angle:add(self.avel:scale(dt))

    local pos_x = ((self.center.x / w) * 2 - 1) * (self.ortho_size * aspect)
    local pos_y = (1 - (self.center.y / h) * 2) * self.ortho_size

    local rotation = mmath.mat4_multiply(mmath.mat4_rotateY(self.angle.y), mmath.mat4_rotateX(self.angle.x))
    rotation = mmath.mat4_multiply(rotation, mmath.mat4_rotateZ(self.angle.z))

    -- apply the scale factor (default: ortho_size) before rotation & translation
    local scale_mat = mmath.mat4_scale(self.scale, self.scale, self.scale)
    local rot_scale = mmath.mat4_multiply(rotation, scale_mat)

    self.model = mmath.mat4_multiply(mmath.mat4_translate(pos_x, pos_y, 0), rot_scale)
    self.view = mmath.mat4_lookAt({0, 0, 12}, {0, 0, 0}, {0, 1, 0})

    self.proj = mmath.mat4_ortho(
        -self.ortho_size * aspect,
        self.ortho_size * aspect,
        -self.ortho_size,
        self.ortho_size,
        -100,
        100
    )
end

return Model