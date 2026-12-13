//
//  main.swift
//  Launchpad
//
//  Entry point. Keeps the delegate alive for the lifetime of the process.
//

import AppKit

let application = NSApplication.shared
let appDelegate = AppDelegate()

application.delegate = appDelegate
application.setActivationPolicy(.regular)
application.run()
