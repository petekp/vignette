import Darwin
import Foundation

/// The checkout that serves a page from this Mac: where the process listening on the page's port
/// works. It reads the processes with libproc and runs none, and blocks, so it never runs on the main
/// thread. A process Vignette may not read, such as another user's, is passed over.
enum LivePageServer {
    /// The port of a page this Mac serves: an `http` or `https` page at `localhost`, `127.0.0.1` or
    /// `[::1]` that names its port. Nil for any other page.
    static func localPort(of location: String) -> UInt16? {
        guard let url = URL(string: location), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host(percentEncoded: false)?.lowercased(), let port = url.port.flatMap(UInt16.init(exactly:)),
              ["localhost", "127.0.0.1", "::1", "[::1]"].contains(host) else { return nil }
        return port
    }

    /// The top-level folder of the checkout serving `location`, where every process listening on its
    /// port works, resolved as a session's folder is (`SessionPlaces.Found.checkoutFolder`). Nil for a
    /// page this Mac does not serve, when no process Vignette can read listens on its port, or when the
    /// listeners work in different checkouts or in none, as a server in Docker does.
    static func checkoutFolder(serving location: String) -> String? {
        guard let port = localPort(of: location) else { return nil }
        let folders = listeners(on: port).compactMap(folder(of:)).map { SessionPlaces.resolve(folder: $0).checkoutFolder }
        guard let first = folders.first ?? nil, folders.allSatisfy({ $0 == first }) else { return nil }
        return first
    }

    /// The processes listening for TCP connections on `port`.
    static func listeners(on port: UInt16) -> [pid_t] {
        let room = proc_listpids(UInt32(PROC_ALL_PIDS), 0, nil, 0)
        guard room > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(room) / MemoryLayout<pid_t>.stride)
        let filled = pids.withUnsafeMutableBytes { proc_listpids(UInt32(PROC_ALL_PIDS), 0, $0.baseAddress, Int32($0.count)) }
        return pids.prefix(max(0, Int(filled)) / MemoryLayout<pid_t>.stride).filter { $0 > 0 && listens($0, on: port) }
    }

    private static func listens(_ pid: pid_t, on port: UInt16) -> Bool {
        let room = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard room > 0 else { return false }
        var files = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(room) / MemoryLayout<proc_fdinfo>.stride)
        let filled = files.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, Int32($0.count)) }
        return files.prefix(max(0, Int(filled)) / MemoryLayout<proc_fdinfo>.stride).contains { file in
            file.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) && listeningPort(of: pid, socket: file.proc_fd) == port
        }
    }

    /// The local port of socket `socket` of process `pid` when it is a TCP socket that listens.
    private static func listeningPort(of pid: pid_t, socket: Int32) -> UInt16? {
        var info = socket_fdinfo()
        let size = Int32(MemoryLayout<socket_fdinfo>.size)
        guard proc_pidfdinfo(pid, socket, PROC_PIDFDSOCKETINFO, &info, size) == size,
              Int(info.psi.soi_kind) == Int(SOCKINFO_TCP) else { return nil }
        let tcp = info.psi.soi_proto.pri_tcp
        guard Int(tcp.tcpsi_state) == Int(TSI_S_LISTEN) else { return nil }
        // libproc gives the port in network byte order.
        return UInt16(bigEndian: UInt16(truncatingIfNeeded: tcp.tcpsi_ini.insi_lport))
    }

    /// The folder process `pid` works in.
    static func folder(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : path
    }
}
