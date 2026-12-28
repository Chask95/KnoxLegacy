-- KL_TestSuite.lua
-- Unified entry point for the Knox Legacy automated test suite.
-- Run in the Project Zomboid debug console with: KL_RunTestSuite()
-- Safe to load in any alphabetical order (before or after KL_Core.lua / KL_TestRunner.lua).
-- Author: KnoxLegacyDev

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.TestSuite = KnoxLegacy.TestSuite or {}

local KL = KnoxLegacy
local TestSuite = KL.TestSuite

local function emitLine(text)
    if type(print) == "function" then
        pcall(print, tostring(text))
    end
end

local function logSummary(text, isErr)
    if KL.Log then
        if isErr and type(KL.Log.err) == "function" then
            pcall(KL.Log.err, "TESTSUITE", text)
            return
        elseif (not isErr) and type(KL.Log.info) == "function" then
            pcall(KL.Log.info, "TESTSUITE", text)
            return
        end
    end
    emitLine("[KnoxLegacy][TESTSUITE] " .. tostring(text))
end

function TestSuite.resolveRunner()
    if KL.TestRunner and type(KL.TestRunner.runAll) == "function" then
        return KL.TestRunner
    end
    if KL.Tests and type(KL.Tests.runAll) == "function" then
        return KL.Tests
    end
    if type(require) == "function" then
        pcall(require, "KL_TestRunner")
    end
    if KL.TestRunner and type(KL.TestRunner.runAll) == "function" then
        return KL.TestRunner
    end
    if KL.Tests and type(KL.Tests.runAll) == "function" then
        return KL.Tests
    end
    return nil
end

function TestSuite.printReport(passed, failed, total, results)
    local ver = tostring((KL and KL.VERSION) or "2.2.0")
    emitLine("=== Knox Legacy TestSuite (" .. ver .. ") ===")
    if type(results) == "table" then
        for i = 1, #results do
            local r = results[i]
            if type(r) == "table" then
                if r.ok then
                    emitLine(string.format("[PASS] #%02d %s", i, tostring(r.name or "unnamed")))
                else
                    emitLine(string.format("[FAIL] #%02d %s -> %s",
                        i, tostring(r.name or "unnamed"), tostring(r.err or "unknown error")))
                end
            end
        end
    end
    local footer = string.format("=== KL_TESTSUITE_SUMMARY passed=%d failed=%d total=%d ===",
        tonumber(passed) or 0, tonumber(failed) or 0, tonumber(total) or 0)
    emitLine(footer)
    logSummary(footer, (tonumber(failed) or 0) > 0)
end

function TestSuite.runAll()
    local runner = TestSuite.resolveRunner()
    if not runner then
        local results = {
            { name = "KL_TestRunner availability", ok = false, err = "KL.TestRunner.runAll not found" },
        }
        TestSuite.printReport(0, 1, 0, results)
        return 0, 1, 0, results
    end

    local ok, res = pcall(runner.runAll)
    if not ok or type(res) ~= "table" then
        local errMsg = (not ok) and tostring(res) or "KL.TestRunner.runAll returned non-table result"
        local results = {
            { name = "KL_TestRunner execution", ok = false, err = errMsg },
        }
        TestSuite.printReport(0, 1, 0, results)
        return 0, 1, 0, results
    end

    local results = (type(res.results) == "table") and res.results or {}
    local passed = tonumber(res.passed) or 0
    local failed = tonumber(res.failed) or 0
    local total = tonumber(res.total) or #results

    TestSuite.printReport(passed, failed, total, results)
    return passed, failed, total, results
end

TestSuite.run = TestSuite.runAll

-- Global console convenience hook (prefixed with KL_)
function KL_RunTestSuite()
    return KnoxLegacy.TestSuite.runAll()
end

return TestSuite
