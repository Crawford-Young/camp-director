--!strict
-- Loads WorldArt's published meshes for the world build (Furnishings' furniture, CampBuilder's props). Each id loads
-- with InsertService:LoadAsset (yields, may fail) once per server; a caller during the load waits for it; a failed
-- load warns once and its callers keep whatever placeholder they stood (boxes, or nothing).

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

return Art
