local Cache = require("cache")

local function assert_eq(actual, expected, msg)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", msg, tostring(expected), tostring(actual)))
    end
end

print("Running tests...")

-- Test Basic Set/Get
local c = Cache.new({ max_size = 2, default_ttl = 10 })
c:set("a", 1)
assert_eq(c:get("a"), 1, "Basic get failed")
assert_eq(c:size(), 1, "Size should be 1")

-- Test TTL
local c_ttl = Cache.new({ default_ttl = 0 })
c_ttl:set("short", "gone", 0)
-- Wait slightly for expiration
local start = os.time()
while os.time() == start do end
assert_eq(c_ttl:get("short"), nil, "TTL expiration failed")

-- Test Capacity/Eviction
local c_cap = Cache.new({ max_size = 2 })
c_cap:set("1", "one")
c_cap:set("2", "two")
c_cap:set("3", "three") -- Should evict "1"
assert_eq(c_cap:get("1"), nil, "Eviction failed")
assert_eq(c_cap:get("2"), "two", "Wrong key evicted")
assert_eq(c_cap:get("3"), "three", "New key not found")

-- Test Purge
local c_purge = Cache.new({ default_ttl = 0 })
c_purge:set("p1", "val1", 0)
c_purge:set("p2", "val2", 100)
local start_p = os.time()
while os.time() == start_p do end
assert_eq(c_purge:purge(), 1, "Purge should report one removed entry")
assert_eq(c_purge:size(), 1, "Purge failed to remove expired item")
assert_eq(c_purge:get("p2"), "val2", "Purge removed non-expired item")

-- Test Clear
local c_clear = Cache.new({ max_size = 10 })
c_clear:set("x", 1)
c_clear:set("y", 2)
c_clear:clear()
assert_eq(c_clear:size(), 0, "Clear failed to reset size")
assert_eq(c_clear:get("x"), nil, "Clear failed to remove elements")

-- Test Exists
local c_ex = Cache.new({ max_size = 10 })
c_ex:set("key", "val")
assert_eq(c_ex:exists("key"), true, "exists() should return true for existing key")
assert_eq(c_ex:exists("missing"), false, "exists() should return false for missing key")

-- Test Touch and TTL
local c_time = Cache.new({ default_ttl = 10 })
c_time:set("t1", "val", 5)
local initial_ttl = c_time:ttl("t1")
assert_eq(initial_ttl <= 5, true, "Initial TTL too high")
assert_eq(initial_ttl > 0, true, "Initial TTL too low")

c_time:touch("t1", 20)
local touched_ttl = c_time:ttl("t1")
assert_eq(touched_ttl <= 20, true, "Touched TTL too high")
assert_eq(touched_ttl > 5, true, "Touched TTL did not increase")
assert_eq(c_time:ttl("missing"), -1, "ttl() for missing key should be -1")

-- Test Keys
local c_keys = Cache.new({ max_size = 10 })
c_keys:set("k1", 1)
c_keys:set("k2", 2)
local keys = c_keys:keys()
assert_eq(#keys, 2, "keys() should return 2 keys")
local found1, found2 = false, false
for _, k in ipairs(keys) do
    if k == "k1" then found1 = true end
    if k == "k2" then found2 = true end
end
assert_eq(found1 and found2, true, "keys() missing expected keys")

-- Test mset
local c_mset = Cache.new({ max_size = 10 })
c_mset:mset({ m1 = "val1", m2 = "val2", m3 = "val3" })
assert_eq(c_mset:size(), 3, "mset() size failed")
assert_eq(c_mset:get("m1"), "val1", "mset() value 1 failed")
assert_eq(c_mset:get("m2"), "val2", "mset() value 2 failed")
assert_eq(c_mset:get("m3"), "val3", "mset() value 3 failed")

-- Test mget
local c_mget = Cache.new({ max_size = 10 })
c_mget:set("g1", "v1")
c_mget:set("g2", "v2")
local results = c_mget:mget({"g1", "g2", "g3"})
assert_eq(results["g1"], "v1", "mget() value g1 failed")
assert_eq(results["g2"], "v2", "mget() value g2 failed")
assert_eq(results["g3"], nil, "mget() should return nil for missing key")

-- Test flexible mget input
local c_mget2 = Cache.new({ max_size = 10 })
c_mget2:set("x", 10)
c_mget2:set("y", 20)
local hash_results = c_mget2:mget({ x = true, y = true })
assert_eq(hash_results.x, 10, "mget() hash-style lookup failed")
assert_eq(hash_results.y, 20, "mget() hash-style lookup failed")
local vararg_results = c_mget2:mget("x", "y")
assert_eq(vararg_results.x, 10, "mget() varargs lookup failed")
assert_eq(vararg_results.y, 20, "mget() varargs lookup failed")

-- Test mixed collection keys
local c_mixed = Cache.new({ max_size = 10 })
c_mixed:set("a", 1)
c_mixed:set("b", 2)
c_mixed:set("c", 3)
local mixed_results = c_mixed:mget({ "a", b = true })
assert_eq(mixed_results.a, 1, "mget() mixed collection failed")
assert_eq(mixed_results.b, 2, "mget() mixed collection failed")
local mixed_deleted = c_mixed:mdelete({ "a", b = true, "missing" })
assert_eq(mixed_deleted, 2, "mdelete() mixed collection count failed")
assert_eq(c_mixed:get("c"), 3, "mdelete() mixed collection removed wrong key")

local c_mixed2 = Cache.new({ max_size = 10 })
c_mixed2:set(1, "one")
c_mixed2:set("two", "two")
local mixed2_results = c_mixed2:mget({ [1] = true, two = true })
assert_eq(mixed2_results[1], "one", "mget() mixed integer-key collection failed")
assert_eq(mixed2_results.two, "two", "mget() mixed integer-key collection failed")

-- Test Increment/Decrement
local c_inc = Cache.new({ max_size = 10 })
assert_eq(c_inc:increment("counter"), 1, "Inc missing key should start at 1")
assert_eq(c_inc:increment("counter"), 2, "Inc existing key failed")
assert_eq(c_inc:increment("counter", 5), 7, "Inc with amount failed")
assert_eq(c_inc:decrement("counter"), 6, "Dec existing key failed")
assert_eq(c_inc:decrement("counter", 3), 3, "Dec with amount failed")
assert_eq(c_inc:decrement("missing"), -1, "Dec missing key should start at 0 then dec")

-- Test Inc/Dec with non-numeric
c_inc:set("string", "not a number")
assert_eq(c_inc:increment("string"), 1, "Inc on non-numeric should reset to 0 then inc")

-- Test get_all
local c_all = Cache.new({ max_size = 10 })
c_all:set("a1", "v1")
c_all:set("a2", "v2", 0)
local start_all = os.time()
while os.time() == start_all do end
local all = c_all:get_all()
assert_eq(all["a1"], "v1", "get_all() missing valid key")
assert_eq(all["a2"], nil, "get_all() should not return expired key")

-- Test Values
local c_values = Cache.new({ max_size = 10 })
c_values:set("v1", 10)
c_values:set("v2", 20)
local values = c_values:values()
assert_eq(#values, 2, "values() count failed")
local found10, found20 = false, false
for _, value in ipairs(values) do
    if value == 10 then found10 = true end
    if value == 20 then found20 = true end
end
assert_eq(found10 and found20, true, "values() missing expected values")

-- Test mdelete
local c_mdel = Cache.new({ max_size = 10 })
c_mdel:set("d1", 1)
c_mdel:set("d2", 2)
c_mdel:set("d3", 3)
local deleted = c_mdel:mdelete({"d1", "d2", "missing"})
assert_eq(deleted, 2, "mdelete() count failed")
assert_eq(c_mdel:size(), 1, "mdelete() size failed")
assert_eq(c_mdel:get("d3"), 3, "mdelete() removed wrong key")

local c_mdel2 = Cache.new({ max_size = 10 })
c_mdel2:set("a", 1)
c_mdel2:set("b", 2)
assert_eq(c_mdel2:mdelete("a", "b"), 2, "mdelete() varargs failed")
assert_eq(c_mdel2:size(), 0, "mdelete() varargs size failed")

-- Test expired entries are treated as absent
local c_exp = Cache.new({ default_ttl = 0 })
c_exp:set("expired", "value", 0)
local start_exp = os.time()
while os.time() == start_exp do end
assert_eq(c_exp:exists("expired"), false, "exists() should be false for expired key")
assert_eq(c_exp:size(), 0, "size() should exclude expired keys")
assert_eq(#c_exp:keys(), 0, "keys() should exclude expired keys")
assert_eq(#c_exp:values(), 0, "values() should exclude expired keys")

-- Test get_or_set
local c_gos = Cache.new({ max_size = 10, default_ttl = 10 })
assert_eq(c_gos:get_or_set("gos", "value"), "value", "get_or_set initial failed")
assert_eq(c_gos:get_or_set("gos", "other"), "value", "get_or_set existing failed")
assert_eq(c_gos:get("gos"), "value", "get_or_set stored failed")
assert_eq(c_gos:get_or_set("factory", function() return 42 end), 42, "get_or_set factory failed")
assert_eq(c_gos:get("factory"), 42, "get_or_set factory stored failed")

-- Test setnx
local c_setnx = Cache.new({ max_size = 10 })
assert_eq(c_setnx:setnx("nx", "value"), true, "setnx() should succeed for missing key")
assert_eq(c_setnx:setnx("nx", "other"), false, "setnx() should fail for existing key")
assert_eq(c_setnx:get("nx"), "value", "setnx() stored wrong value")

-- Test getset
local c_getset = Cache.new({ max_size = 10 })
c_getset:set("gs", "old")
assert_eq(c_getset:getset("gs", "new"), "old", "getset() should return old value")
assert_eq(c_getset:get("gs"), "new", "getset() should store new value")
assert_eq(c_getset:getset("missing", "value"), nil, "getset() should return nil for missing key")

-- Test ttl=0 with nonzero default_ttl (zero must not fall back to default)
local c_ttl0 = Cache.new({ default_ttl = 100 })
c_ttl0:set("zero", "gone", 0)
local start_z = os.time()
while os.time() == start_z do end
assert_eq(c_ttl0:get("zero"), nil, "set with ttl=0 should expire immediately")
assert_eq(c_ttl0:exists("zero"), false, "exists should be false after ttl=0")

c_ttl0:mset({ a = 1, b = 2 }, 0)
local start_m = os.time()
while os.time() == start_m do end
assert_eq(c_ttl0:size(), 0, "mset with ttl=0 should expire")

c_ttl0:set("touchzero", "v", 5)
assert_eq(c_ttl0:touch("touchzero", 0), true, "touch with ttl=0 should succeed")
local start_t = os.time()
while os.time() == start_t do end
assert_eq(c_ttl0:get("touchzero"), nil, "touch with ttl=0 should expire immediately")

-- Test increment/decrement by zero (zero must not fall back to 1)
local c_zeroamt = Cache.new({ max_size = 10 })
assert_eq(c_zeroamt:increment("z", 0), 0, "increment by 0 on missing should be 0")
assert_eq(c_zeroamt:increment("z", 0), 0, "increment by 0 on existing should be unchanged")
assert_eq(c_zeroamt:decrement("z", 0), 0, "decrement by 0 should be unchanged")

-- Test nil option defaults
local c_nil = Cache.new({})
assert_eq(c_nil.max_size, 1000, "default max_size")
assert_eq(c_nil.default_ttl, 3600, "default default_ttl")

-- Test zero option values are preserved
local c_zeroopt = Cache.new({ max_size = 0, default_ttl = 0 })
assert_eq(c_zeroopt.max_size, 0, "max_size=0 should be preserved")
assert_eq(c_zeroopt.default_ttl, 0, "default_ttl=0 should be preserved")

-- Test nil-safe and mixed mget/mdelete usage
local c_nilargs = Cache.new({ max_size = 10 })
assert_eq(#c_nilargs:mget(nil), 0, "mget(nil) should return an empty table")
c_nilargs:set("n1", 1)
c_nilargs:set("n2", 2)
assert_eq(c_nilargs:mdelete({}, "n1", "n2"), 2, "mdelete() should combine empty tables and varargs")
assert_eq(c_nilargs:size(), 0, "mdelete() mixed usage should remove all keys")

-- Test setnx on an expired key
local c_setnx_exp = Cache.new({ max_size = 10, default_ttl = 0 })
c_setnx_exp:set("expired", "old", 0)
local start_nx = os.time()
while os.time() == start_nx do end
assert_eq(c_setnx_exp:setnx("expired", "new"), true, "setnx() should succeed for an expired key")
assert_eq(c_setnx_exp:get("expired"), "new", "setnx() should store the new value")

-- Test nil-key safety
local c_nilkey = Cache.new({ max_size = 10 })
local size_before = c_nilkey:size()
c_nilkey:set(nil, "x")
assert_eq(c_nilkey:size(), size_before, "set(nil) should not change size")
assert_eq(c_nilkey:get(nil), nil, "get(nil) should be nil")
assert_eq(c_nilkey:increment(nil), 0, "increment(nil) should not corrupt size")
assert_eq(c_nilkey:size(), size_before, "increment(nil) should not change size")

-- Test peek
local c_peek = Cache.new({ max_size = 2, default_ttl = 10 })
assert_eq(c_peek:peek("missing"), nil, "peek() should return nil for a missing key")
c_peek:set("a", 1)
c_peek:set("b", 2)
assert_eq(c_peek:peek("a"), 1, "peek() should return the stored value")
c_peek:set("c", 3) -- "a" remains least recently used because peek did not promote it
assert_eq(c_peek:get("a"), nil, "peek() should not mark a key recently used")
assert_eq(c_peek:get("b"), 2, "peek() should leave other entries intact")
assert_eq(c_peek:get("c"), 3, "peek() should leave the new entry intact")

local c_peek_exp = Cache.new({ default_ttl = 0 })
c_peek_exp:set("expired", "value", 0)
local start_peek = os.time()
while os.time() == start_peek do end
assert_eq(c_peek_exp:peek("expired"), nil, "peek() should return nil for an expired key")
assert_eq(c_peek_exp:exists("expired"), false, "peek() should remove an expired key")

-- Test collection boolean markers
local c_markers = Cache.new({ max_size = 10 })
c_markers:set("a", 1)
c_markers:set("b", 2)
c_markers:set("c", 3)
local marker_results = c_markers:mget({ a = true, b = false, c = 0 })
assert_eq(marker_results.a, 1, "mget() should include true boolean markers")
assert_eq(marker_results.b, nil, "mget() should ignore false boolean markers")
assert_eq(marker_results.c, 3, "mget() should include non-boolean values for string keys")
local marker_deleted = c_markers:mdelete({ a = false, b = true, c = true })
assert_eq(marker_deleted, 2, "mdelete() should count only true boolean markers")
assert_eq(c_markers:get("a"), 1, "mdelete() should not remove false-marked keys")
assert_eq(c_markers:get("b"), nil, "mdelete() should remove true-marked keys")
assert_eq(c_markers:get("c"), nil, "mdelete() should remove true-marked keys")

local c_markers2 = Cache.new({ max_size = 10 })
c_markers2:set("x", 10)
local false_only = c_markers2:mget({ x = false })
local false_only_count = 0
for _ in pairs(false_only) do false_only_count = false_only_count + 1 end
assert_eq(false_only_count, 0, "mget() should ignore an all-false marker table")
assert_eq(c_markers2:get("x"), 10, "ignored false marker should not alter cache")

local c_markers3 = Cache.new({ max_size = 10 })
c_markers3:set("keep", 1)
local mixed_marker_results = c_markers3:mget({ "keep", drop = false })
assert_eq(mixed_marker_results.keep, 1, "mget() mixed collection should keep array values")
local mixed_marker_count = 0
for _ in pairs(mixed_marker_results) do mixed_marker_count = mixed_marker_count + 1 end
assert_eq(mixed_marker_count, 1, "mget() mixed collection should ignore false markers")

-- Test invalid cache options fall back to defaults
local c_invalid_opts = Cache.new({ max_size = "not-a-number", default_ttl = {} })
assert_eq(c_invalid_opts.max_size, 1000, "invalid max_size should fall back to default")
assert_eq(c_invalid_opts.default_ttl, 3600, "invalid default_ttl should fall back to default")

local c_negative_size = Cache.new({ max_size = -1 })
assert_eq(c_negative_size.max_size, 1000, "negative max_size should fall back to default")

local c_nan_size = Cache.new({ max_size = "nan" })
assert_eq(c_nan_size.max_size, 1000, "non-finite max_size should fall back to default")

local c_inf_size = Cache.new({ max_size = "inf" })
assert_eq(c_inf_size.max_size, 1000, "infinite max_size should fall back to default")

local c_invalid_ttl = Cache.new({ default_ttl = "bad" })
assert_eq(c_invalid_ttl.default_ttl, 3600, "invalid default_ttl should fall back to default")

-- Test touch promotes LRU recency
local c_touch_lru = Cache.new({ max_size = 2, default_ttl = 10 })
c_touch_lru:set("a", 1)
c_touch_lru:set("b", 2)
assert_eq(c_touch_lru:touch("a", 5), true, "touch should succeed")
c_touch_lru:set("c", 3)
assert_eq(c_touch_lru:get("a"), 1, "touch should mark a key recently used")
assert_eq(c_touch_lru:get("b"), nil, "touch should leave the previous key evictable")
assert_eq(c_touch_lru:get("c"), 3, "new key should remain after touch promotion")

-- Test negative default_ttl falls back to default
local c_neg_ttl = Cache.new({ default_ttl = -1 })
assert_eq(c_neg_ttl.default_ttl, 3600, "negative default_ttl should fall back to default")

-- Test negative-zero option normalization
local c_neg_zero = Cache.new({ max_size = -0, default_ttl = -0 })
assert_eq(c_neg_zero.max_size, 0, "negative zero max_size should normalize to zero")
assert_eq(c_neg_zero.default_ttl, 0, "negative zero default_ttl should normalize to zero")

-- Test pop
local c_pop = Cache.new({ max_size = 10 })
c_pop:set("p", 42)
assert_eq(c_pop:pop("p"), 42, "pop() should return the stored value")
assert_eq(c_pop:get("p"), nil, "pop() should remove the key")
assert_eq(c_pop:size(), 0, "pop() should decrement size")
assert_eq(c_pop:pop("missing"), nil, "pop() should return nil for a missing key")
assert_eq(c_pop:pop(nil), nil, "pop() should handle nil keys")
assert_eq(c_pop:take("absent"), nil, "take alias should work")

-- Test persist
local c_persist = Cache.new({ default_ttl = 1 })
c_persist:set("p", "value", 1)
assert_eq(c_persist:persist("p"), true, "persist() should succeed for a live key")
assert_eq(c_persist:get("p"), "value", "persist() should keep the value")
assert_eq(c_persist:ttl("p"), -1, "persist() should remove the expiration")
local start_persist = os.time()
while os.time() == start_persist do end
assert_eq(c_persist:get("p"), "value", "persisted key should survive expiration time")
assert_eq(c_persist:persist("missing"), false, "persist() should fail for a missing key")
assert_eq(c_persist:persist(nil), false, "persist() should handle nil keys")

-- Test non-finite default TTL fallback in resolve_ttl
local c_nonfinite_default = Cache.new({ default_ttl = 10 })
c_nonfinite_default.default_ttl = math.huge
c_nonfinite_default:set("inf", "value")
assert_eq(c_nonfinite_default:ttl("inf"), 0, "non-finite default TTL should fall back to 0")

c_nonfinite_default.default_ttl = "nan"
c_nonfinite_default:set("nan", "value")
assert_eq(c_nonfinite_default:ttl("nan"), 0, "invalid default TTL should fall back to 0")

c_nonfinite_default.default_ttl = math.huge
c_nonfinite_default:set("badttl", "value", "not-a-number")
assert_eq(c_nonfinite_default:ttl("badttl"), 0, "invalid per-key TTL should use validated default TTL")

-- Test non-finite cached values in increment/decrement
local c_inc_base = Cache.new({ max_size = 10 })
c_inc_base:set("huge", math.huge)
assert_eq(c_inc_base:increment("huge", 1), 1, "increment on a non-finite base should reset to 0")
c_inc_base:set("nanstr", "nan")
assert_eq(c_inc_base:increment("nanstr", 2), 2, "increment on a non-finite string base should reset to 0")
c_inc_base:set("neghuge", -math.huge)
assert_eq(c_inc_base:decrement("neghuge", 1), -1, "decrement on a non-finite base should reset to 0")

print("All tests passed!")
