-- Run by addon-ci's smoke test before the addon loads (see 42ndDesign/addon-ci README).
-- Subassembly embeds LibStub in Libs/. The fake client stubs every unknown global, so the
-- embedded LibStub would find a stub where `_G.LibStub` should be nil on a fresh client and
-- fail on `LibStub.minor < LIBSTUB_MINOR`. Make it absent so the real one loads.
AddonCI.noStub.LibStub = true

-- Numeric client constants the addon loops and compares over. The fake client would hand
-- back stub tables for these (capitalized unknown globals), which `for` and `<` reject.
NUM_BAG_SLOTS = 4
NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
NUM_BANKBAGSLOTS = 7
ATTACHMENTS_MAX_SEND = 12
ATTACHMENTS_MAX_RECEIVE = 16
