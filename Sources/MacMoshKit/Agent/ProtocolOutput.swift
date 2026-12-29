import Foundation

/// The MCP server's protocol lines go to a private copy of standard output, so a stray write to descriptor 1 can't
/// break the stream (issue #99 part 2, design 4).
public enum ProtocolOutput {
    /// Copies standard output to a new descriptor for the protocol lines, then points descriptor 1 at standard
    /// error. A write to the copy whose reader has gone fails with EPIPE instead of raising SIGPIPE, as
    /// `ProcessRunner` sets on the pipes it writes to. Returns the copy, or -1 when `dup` fails.
    public static func takeOverStandardOutput() -> Int32 {
        let fd = dup(STDOUT_FILENO)
        if fd >= 0 { _ = fcntl(fd, F_SETNOSIGPIPE, 1) }
        _ = dup2(STDERR_FILENO, STDOUT_FILENO)
        return fd
    }

    /// Writes `line` and a newline to `fd`, whole, trying again after an interrupted write. False on any error:
    /// EPIPE means the client has gone.
    public static func write(_ line: String, to fd: Int32) -> Bool {
        let bytes = Array((line + "\n").utf8)
        var offset = 0
        while offset < bytes.count {
            let n = bytes.withUnsafeBytes { raw in Darwin.write(fd, raw.baseAddress! + offset, raw.count - offset) }
            if n > 0 {
                offset += n
            } else if n < 0 && errno == EINTR {
                continue
            } else {
                return false
            }
        }
        return true
    }
}
