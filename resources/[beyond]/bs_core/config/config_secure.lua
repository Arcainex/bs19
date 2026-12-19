-- BeyondSurvival - SecureEvent log and custom stats.

Config = Config or {}

Config.Secure = {
    -- Keep the call log that feeds the F1 Event Monitor. Off = checks still run, nothing is recorded.
    monitor         = true,
    -- Also record accepted calls. Off = refusals and errors only.
    logCalls        = true,
    -- Entries kept in memory (oldest dropped first).
    bufferSize      = 500,
    -- The same refusal from the same player inside this many seconds becomes one row with a count.
    collapseSeconds = 30,
    -- Most rows one Event Monitor request returns.
    monitorRows     = 200,
    -- Print refusals to the server console.
    printRefusals   = false,
    -- Report a player to bs_guard when one collapsed refusal row reaches this count. 0 = never.
    guardFlagAt     = 0,
    guardConfidence = 40,
}

Config.Stats = {
    enabled       = true,
    -- Seconds between drain ticks.
    tickSeconds   = 30,
    -- Seconds between writes of changed vehicle stats.
    saveSeconds   = 120,
    -- Player stats keep draining while dead or downed.
    drainWhenDead = false,
}
