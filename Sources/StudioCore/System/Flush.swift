#if canImport(Glibc)
@preconcurrency import Glibc  // stdout is a variable there
#else
import Darwin
#endif

// Sends what was printed right away, for who reads it line by line. Not with fflush(nil): it goes through every
// open file, and macOS can hang for good when another thread opens or closes one meanwhile
public func flushPrinted() { fflush(stdout) }
