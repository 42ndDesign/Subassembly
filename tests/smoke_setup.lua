-- Run by addon-ci's smoke test before the addon loads (see 42ndDesign/addon-ci README).
-- Subassembly embeds LibStub in Libs/. The fake client stubs every unknown global, so the
-- embedded LibStub would find a stub where `_G.LibStub` should be nil on a fresh client and
-- fail on `LibStub.minor < LIBSTUB_MINOR`. Make it absent so the real one loads.
AddonCI.noStub.LibStub = true
