package main

import (
    "fmt"
    "sync"
    "time"
)

type DeviceSet struct {
    sync.Mutex
    nrDeletedDevices int
}

// simulating the original code with bugs
func (devices *DeviceSet) cleanupDeletedDevicesBuggy() {
    devices.Lock()

    if devices.nrDeletedDevices == 0 {
        return // mutex not released
    }

    devices.Unlock()
}

// simulating the fixed code
func (devices *DeviceSet) cleanupDeletedDevicesFixed() {
    devices.Lock()

    if devices.nrDeletedDevices == 0 {
        devices.Unlock()
        return
    }

    devices.Unlock()
}

func checkLock(name string, devices *DeviceSet) {
    done := make(chan bool, 1)

    go func() {
        devices.Lock()
        defer devices.Unlock()
        done <- true
    }()

    select {
    case <-done:
        fmt.Println(name, ": lock acquired")
    case <-time.After(2 * time.Second):
        fmt.Println(name, ": timed out acquiring the lock, deadlock")
    }
}

func main() {
    fmt.Println("===== Docker moby#17176 minimal reproduction =====")

    buggy := &DeviceSet{nrDeletedDevices: 0}
    buggy.cleanupDeletedDevicesBuggy()
    checkLock("original code", buggy)

    fixed := &DeviceSet{nrDeletedDevices: 0}
    fixed.cleanupDeletedDevicesFixed()
    checkLock("fixed code", fixed)
}
