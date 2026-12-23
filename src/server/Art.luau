--!strict
-- Loads WorldArt's published meshes for the world build (Furnishings' furniture, CampBuilder's props). Each id loads
-- with InsertService:LoadAsset (yields, may fail) once per server; a caller during the load waits for it; a failed
-- load warns once and its callers keep whatever placeholder they stood (boxes, or nothing).
-- Art.mesh makes a single part from a mesh and a texture id instead, afresh on each call.

local InsertService = game:GetService("InsertService")

local Art = {}

-- An anchored Model pivoted on the bottom centre of its bounding box, and that box's size.
export type Template = { model: Model, size: Vector3 }

-- Loaded templates by id (false: failed), and the threads waiting on a load in flight.
local templates: { [number]: Template | false } = {}
local waiting: { [number]: { thread } } = {}

local function load(id: number): Template
	local model = InsertService:LoadAsset(id) :: Model
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
		end
	end
	local box, size = model:GetBoundingBox()
	model.WorldPivot = CFrame.new(box.Position - Vector3.new(0, size.Y / 2, 0))
	return { model = model, size = size }
end

-- The template for `id`, loading it on first use (yields). Nil when it failed.
function Art.template(id: number): Template?
	local cached = templates[id]
	if cached ~= nil then
		return cached or nil
	end
	local queue = waiting[id]
	if queue then
		table.insert(queue, coroutine.running())
		return coroutine.yield()
	end
	waiting[id] = {}
	local ok, result = pcall(load, id)
	if not ok then
		warn(`[World] asset {id} did not load, keeping its placeholder: {result}`)
	end
	local loaded: Template? = if ok then result else nil
	templates[id] = loaded or false
	local queued = waiting[id]
	waiting[id] = nil
	for _, thread in queued do
		task.spawn(thread, loaded)
	end
	return loaded
end

-- From its own thread, deferred so the caller parents `parent` first: a clone of mesh `id` scaled by `scale`, its
-- bottom centre at `at`, named `name`, in `parent`; `placeholder` (if any) is destroyed once it stands. Nothing
-- happens when the load fails or `parent` has left the world first.
function Art.stand(parent: Instance, name: string, id: number, scale: number, at: CFrame, placeholder: Instance?)
	task.defer(function()
		local t = Art.template(id)
		if not (t and parent.Parent) then
			return
		end
		local clone = t.model:Clone()
		clone.Name = name
		if math.abs(scale - 1) > 1e-3 then
			clone:ScaleTo(scale)
		end
		clone:PivotTo(at)
		clone.Parent = parent
		if placeholder then
			placeholder:Destroy()
		end
	end)
end

-- From its own thread: a non-colliding MeshPart created directly from `meshId` + `textureId` sized to `size` at
-- `cframe`, named `name`, in `parent`; if `placeholder` is a BasePart it is hidden once the mesh stands so its
-- collision remains intact (and stays visible if loading fails).
function Art.mesh(
	parent: Instance,
	name: string,
	meshId: number,
	textureId: number,
	size: Vector3,
	cframe: CFrame,
	placeholder: BasePart?
)
	task.defer(function()
		local ok, result = pcall(function()
			return InsertService:CreateMeshPartAsync(
				`rbxassetid://{meshId}`,
				Enum.CollisionFidelity.Box,
				Enum.RenderFidelity.Automatic
			)
		end)
		if not ok or not result then
			warn(`[World] mesh {meshId} did not load, keeping its placeholder: {result}`)
			return
		end
		if not parent.Parent then
			result:Destroy()
			return
		end
		local part = result :: MeshPart
		part.Name = name
		part.Anchored = true
		part.CanCollide = false
		part.TextureID = `rbxassetid://{textureId}`
		part.Size = size
		part.CFrame = cframe
		part.Parent = parent
		if placeholder then
			placeholder.Transparency = 1
		end
	end)
end

return Art
