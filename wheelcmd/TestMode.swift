//
//  TestMode.swift
//  wheelcmd
//
//  Global test mode flag to prevent disk writes and external operations during testing
//

import Foundation

/// Global test mode flag - when true, prevents disk writes, API calls, and other external operations during testing
#if DEBUG
var isTestMode: Bool = false
#else
let isTestMode: Bool = false
#endif
