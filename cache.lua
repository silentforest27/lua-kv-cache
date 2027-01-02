local Cache = {}
Cache.__index = Cache

local function normalize_option(value, default)
    if value == nil then
        return default
    end
    local numeric = tonumber(value)
    if type(numeric) ~= "number" or numeric ~= numeric or numeric == math.huge or numeric == -math.huge then
        return default
    end
    if numeric == 0 then
        numeric = 0
    end
    return numeric
end

local function now()
    return os.time()
end

local function is_expired(entry, t)
    return entry.expires ~= nil and entry.expires < t
end

local function remove_node(self, entry)
    if self.entries[entry.key] ~= entry then
        return
    end
    if entry.prev then
        entry.prev.next = entry.next
    else
        self.head = entry.next
    end
    if entry.next then
        entry.next.prev = entry.prev
    else
        self.tail = entry.prev
    end
    entry.prev = nil
    entry.next = nil
    self.entries[entry.key] = nil
    self.n = self.n - 1
end

local function append_node(self, entry)
    entry.prev = self.tail
    entry.next = nil
    if self.tail then
        self.tail.next = entry
    else
        self.head = entry
    end
    self.tail = entry
    self.entries[entry.key] = entry
    self.n = self.n + 1
end

local function move_to_tail(self, entry)
    if self.tail == entry then
        return
    end
    if entry.prev then
        entry.prev.next = entry.next
    else
        self.head = entry.next
    end
    if entry.next then
        entry.next.prev = entry.prev
    end
    entry.prev = self.tail
    entry.next = nil
    if self.tail then
        self.tail.next = entry
    end
    self.tail = entry
    if not self.head then
        self.head = entry
    end
end

local function purge_expired_silent(self, t)
    if t == nil then
        t = now()
    end
    local victim = self.head
    while victim do
        local nxt = victim.next
        if is_expired(victim, t) then
            remove_node(self, victim)
        end
        victim = nxt
    end
end

local function ensure_capacity(self, t)
    local max_size = normalize_option(self.max_size, 1000)
    if max_size < 0 then
        max_size = 1000
    end
    purge_expired_silent(self, t)
    if type(max_size) ~= "number" or max_size < 0 or max_size == 0 then
        return
    end
    while self.n >= max_size and self.head do
        remove_node(self, self.head)
    end
end

local function resolve_ttl(self, ttl, base)
    if ttl == nil then
        ttl = self.default_ttl
    end
    ttl = tonumber(ttl)
    if type(ttl) ~= "number" or ttl ~= ttl or ttl == math.huge or ttl == -math.huge then
        local fallback_ttl = tonumber(self.default_ttl)
        if type(fallback_ttl) ~= "number" or fallback_ttl ~= fallback_ttl or fallback_ttl == math.huge or fallback_ttl == -math.huge or fallback_ttl < 0 then
            fallback_ttl = 0
        end
        ttl = fallback_ttl
    end
    if base == nil then
        base = now()
    end
    if type(base) ~= "number" or base ~= base or base == math.huge or base == -math.huge then
        base = now()
    end
    return base + ttl
end

local function get_live_entry(self, key, t)
    if key == nil then
        return nil
    end
    if t == nil then
        t = now()
    end
    local entry = self.entries[key]
    if not entry then
        return nil
    end
    if is_expired(entry, t) then
        remove_node(self, entry)
        return nil
    end
    return entry
end

local function delete_entry(self, key, t)
    if key == nil then
        return false
    end
    local entry = self.entries[key]
    if not entry then
        return false
    end
    if t == nil then
        t = now()
    end
    if is_expired(entry, t) then
        remove_node(self, entry)
        return false
    end
    remove_node(self, entry)
    return true
end

local function set_entry(self, key, value, ttl, t)
    if key == nil then
        return self
    end
    if t == nil then
        t = now()
    end
    local expires = resolve_ttl(self, ttl, t)
    local entry = self.entries[key]
    if entry and is_expired(entry, t) then
        remove_node(self, entry)
        entry = nil
    end
    if entry then
        entry.value = value
        entry.expires = expires
        move_to_tail(self, entry)
    else
        ensure_capacity(self, t)
        local max_size = normalize_option(self.max_size, 1000)
        if max_size < 0 then
            max_size = 1000
        end
        if type(max_size) == "number" and max_size <= 0 then
            return self
        end
        append_node(self, {
            key = key,
            value = value,
            expires = expires
        })
    end
    return self
end

function Cache.new(options)
    if type(options) ~= "table" then
        options = {}
    end
    local self = setmetatable({}, Cache)
    self.max_size = normalize_option(options.max_size, 1000)
    if self.max_size < 0 then
        self.max_size = 1000
    end
    self.default_ttl = normalize_option(options.default_ttl, 3600)
    if self.default_ttl < 0 then
        self.default_ttl = 3600
    end
    self.entries = {}
    self.head = nil
    self.tail = nil
    self.n = 0
    return self
end

function Cache:set(key, value, ttl)
    return set_entry(self, key, value, ttl, now())
end

function Cache:get(key)
    local t = now()
    local entry = get_live_entry(self, key, t)
    if not entry then
        return nil
    end
    move_to_tail(self, entry)
    return entry.value
end

function Cache:peek(key)
    local t = now()
    local entry = get_live_entry(self, key, t)
    if not entry then
        return nil
    end
    return entry.value
end

function Cache:exists(key)
    local t = now()
    return get_live_entry(self, key, t) ~= nil
end

function Cache:has(key)
    return self:exists(key)
end

function Cache:delete(key)
    return delete_entry(self, key, now())
end

function Cache:pop(key)
    if key == nil then
        return nil
    end
    local t = now()
    local entry = get_live_entry(self, key, t)
    if not entry then
        return nil
    end
    local value = entry.value
    remove_node(self, entry)
    return value
end

function Cache:clear()
    self.entries = {}
    self.head = nil
    self.tail = nil
    self.n = 0
    return self
end

function Cache:purge()
    local t = now()
    local victims = {}
    local node = self.head
    while node do
        if is_expired(node, t) then
            victims[#victims + 1] = node.key
        end
        node = node.next
    end
    local count = 0
    for _, key in ipairs(victims) do
        local entry = self.entries[key]
        if entry and is_expired(entry, t) then
            remove_node(self, entry)
            count = count + 1
        end
    end
    return count
end

function Cache:touch(key, ttl)
    local t = now()
    local entry = get_live_entry(self, key, t)
    if not entry then
        return false
    end
    entry.expires = resolve_ttl(self, ttl, t)
    move_to_tail(self, entry)
    return true
end

function Cache:persist(key)
    if key == nil then
        return false
    end
    local t = now()
    local entry = get_live_entry(self, key, t)
    if not entry then
        return false
    end
    entry.expires = nil
    move_to_tail(self, entry)
    return true
end

function Cache:ttl(key)
    local t = now()
    local entry = get_live_entry(self, key, t)
    if not entry then
        return -1
    end
    if entry.expires == nil then
        return -1
    end
    local remaining = entry.expires - t
    if remaining < 0 then
        remaining = 0
    end
    return remaining
end

function Cache:keys()
    local t = now()
    local result = {}
    local node = self.head
    while node do
        if not is_expired(node, t) then
            result[#result + 1] = node.key
        end
        node = node.next
    end
    return result
end

function Cache:values()
    local t = now()
    local result = {}
    local node = self.head
    while node do
        if not is_expired(node, t) then
            result[#result + 1] = node.value
        end
        node = node.next
    end
    return result
end

function Cache:get_all()
    local t = now()
    local result = {}
    local node = self.head
    while node do
        if not is_expired(node, t) then
            result[node.key] = node.value
        end
        node = node.next
    end
    return result
end

function Cache:size()
    local t = now()
    local count = 0
    local node = self.head
    while node do
        if not is_expired(node, t) then
            count = count + 1
        end
        node = node.next
    end
    return count
end

function Cache:count()
    return self:size()
end

local function expand_table(t, out)
    local has_non_integer = false
    for key in pairs(t) do
        if type(key) ~= "number" or key < 1 or math.floor(key) ~= key then
            has_non_integer = true
        end
    end

    if has_non_integer then
        for key, value in pairs(t) do
            if key ~= nil then
                if type(key) == "number" and key >= 1 and math.floor(key) == key then
                    if type(value) == "boolean" then
                        if value == true then
                            out[#out + 1] = key
                        end
                    elseif value ~= nil then
                        out[#out + 1] = value
                    end
                else
                    if type(value) == "boolean" then
                        if value == true then
                            out[#out + 1] = key
                        end
                    else
                        out[#out + 1] = key
                    end
                end
            end
        end
        return
    end

    local all_boolean = true
    local has_entry = false
    for _, value in pairs(t) do
        has_entry = true
        if type(value) ~= "boolean" or value ~= true then
            all_boolean = false
        end
    end

    if all_boolean and has_entry then
        for key, value in pairs(t) do
            if key ~= nil and value == true then
                out[#out + 1] = key
            end
        end
        return
    end

    local sorted_keys = {}
    for key in pairs(t) do
        sorted_keys[#sorted_keys + 1] = key
    end
    table.sort(sorted_keys)
    for _, key in ipairs(sorted_keys) do
        local value = t[key]
        if type(value) == "boolean" then
            if value == true then
                out[#out + 1] = key
            end
        elseif value ~= nil then
            out[#out + 1] = value
        end
    end
end

local function collect_keys(...)
    local out = {}
    local count = select("#", ...)
    for i = 1, count do
        local arg = select(i, ...)
        if type(arg) == "table" then
            expand_table(arg, out)
        elseif arg ~= nil then
            out[#out + 1] = arg
        end
    end
    return out
end

function Cache:mset(t, ttl)
    if type(t) ~= "table" then
        return self
    end
    local timestamp = now()
    for key, value in pairs(t) do
        if key ~= nil then
            set_entry(self, key, value, ttl, timestamp)
        end
    end
    return self
end

function Cache:mget(...)
    local keys = collect_keys(...)
    local t = now()
    local result = {}
    for _, key in ipairs(keys) do
        if key ~= nil then
            local entry = get_live_entry(self, key, t)
            if entry then
                move_to_tail(self, entry)
                result[key] = entry.value
            else
                result[key] = nil
            end
        end
    end
    return result
end

function Cache:mdelete(...)
    local keys = collect_keys(...)
    local t = now()
    local count = 0
    for _, key in ipairs(keys) do
        if key ~= nil and delete_entry(self, key, t) then
            count = count + 1
        end
    end
    return count
end

function Cache:mdel(...)
    return self:mdelete(...)
end

function Cache:increment(key, amount, ttl)
    if key == nil then
        return 0
    end
    if amount == nil then
        amount = 1
    else
        if type(amount) ~= "number" then
            amount = tonumber(amount)
        end
        if type(amount) ~= "number" or amount ~= amount or amount == math.huge or amount == -math.huge then
            amount = 0
        end
    end

    local t = now()
    local entry = self.entries[key]
    if entry and is_expired(entry, t) then
        remove_node(self, entry)
        entry = nil
    end

    if entry then
        local base = tonumber(entry.value)
        if type(base) ~= "number" or base ~= base or base == math.huge or base == -math.huge then
            base = 0
        end
        local new_value = base + amount
        entry.value = new_value
        if ttl ~= nil then
            entry.expires = resolve_ttl(self, ttl, t)
        end
        move_to_tail(self, entry)
        return new_value
    end

    ensure_capacity(self, t)
    local max_size = normalize_option(self.max_size, 1000)
    if max_size < 0 then
        max_size = 1000
    end
    if type(max_size) == "number" and max_size <= 0 then
        return amount
    end
    append_node(self, {
        key = key,
        value = amount,
        expires = resolve_ttl(self, ttl, t)
    })
    return amount
end

function Cache:decrement(key, amount, ttl)
    if key == nil then
        return 0
    end
    if amount == nil then
        amount = 1
    else
        if type(amount) ~= "number" then
            amount = tonumber(amount)
        end
        if type(amount) ~= "number" or amount ~= amount or amount == math.huge or amount == -math.huge then
            amount = 0
        end
    end
    return self:increment(key, -amount, ttl)
end

function Cache:get_or_set(key, default_value, ttl)
    if key == nil then
        if type(default_value) == "function" then
            return default_value()
        end
        return default_value
    end

    local t = now()
    local entry = get_live_entry(self, key, t)
    if entry then
        move_to_tail(self, entry)
        return entry.value
    end

    local value = default_value
    if type(default_value) == "function" then
        value = default_value()
    end
    set_entry(self, key, value, ttl, t)
    return value
end

function Cache:remember(key, default_value, ttl)
    return self:get_or_set(key, default_value, ttl)
end

function Cache:fetch(key, default_value, ttl)
    return self:get_or_set(key, default_value, ttl)
end

function Cache:setnx(key, value, ttl)
    if key == nil then
        return false
    end
    local t = now()
    if get_live_entry(self, key, t) then
        return false
    end
    set_entry(self, key, value, ttl, t)
    return self.entries[key] ~= nil
end

function Cache:getset(key, value, ttl)
    if key == nil then
        return nil
    end
    local t = now()
    local entry = self.entries[key]
    local old_value = nil
    if entry and not is_expired(entry, t) then
        old_value = entry.value
        entry.value = value
        if ttl ~= nil then
            entry.expires = resolve_ttl(self, ttl, t)
        end
        move_to_tail(self, entry)
    else
        if entry then
            remove_node(self, entry)
        end
        set_entry(self, key, value, ttl, t)
    end
    return old_value
end

Cache.has = Cache.exists
Cache.count = Cache.size
Cache.mdel = Cache.mdelete
Cache.remember = Cache.get_or_set
Cache.fetch = Cache.get_or_set
Cache.take = Cache.pop
Cache.del = Cache.delete
Cache.remove = Cache.delete
Cache.forget = Cache.delete
Cache.incr = Cache.increment
Cache.decr = Cache.decrement
Cache.len = Cache.size
Cache.contains = Cache.exists
Cache.has_key = Cache.exists

Cache.__len = function(self)
    return self:size()
end

Cache.__tostring = function(self)
    return string.format("Cache(size=%d, max_size=%s, default_ttl=%s)", self:size(), tostring(self.max_size), tostring(self.default_ttl))
end

Cache.__pairs = function(self)
    local node = self.head
    local t = now()
    return function()
        while node do
            local current = node
            node = node.next
            if not is_expired(current, t) then
                return current.key, current.value
            end
        end
    end
end

return Cache
