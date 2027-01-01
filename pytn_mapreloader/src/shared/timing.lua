-- Keep client waits and server recovery deadlines in sync. All times are in milliseconds.
MapTiming = {
    streamTimeout = 12000,  -- Maximum wait at each location
    streamOutDelay = 1500,  -- Minimum time away after staging collision loads
    settleDelay = 1500,     -- Minimum wait after each client stop and start
    returnDelay = 1500,     -- Allow local detail to load before fading back in
    restartTimeout = 30000  -- Maximum wait for the restart and client streaming events
}
