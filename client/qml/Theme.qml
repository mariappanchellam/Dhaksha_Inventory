pragma Singleton
import QtQuick

// Colours, formatting helpers and the app-wide toast signal.
QtObject {
    readonly property color navy: "#17362B"
    readonly property color navy2: "#1F4A3A"
    readonly property color primary: "#1F6B4F"
    readonly property color accent: "#C8702A"
    readonly property color bg: "#F4F1EA"
    readonly property color card: "#FFFFFF"
    readonly property color text: "#1D2320"
    readonly property color muted: "#68716C"
    readonly property color line: "#DDD8CC"
    readonly property color good: "#1E9E61"
    readonly property color bad: "#B4441C"

    readonly property var statuses: ["PENDING", "PROCESSING", "DISPATCHED", "COMPLETED", "REJECTED"]

    signal toast(string message, bool isError)
    function notify(message) { toast(message, false) }
    function error(message) { toast(message, true) }

    function statusColor(s) {
        switch (s) {
        case "PENDING": return "#E08A00"
        case "PROCESSING": return "#1463C8"
        case "DISPATCHED": return "#7A4CD0"
        case "COMPLETED": return "#1E9E61"
        case "REJECTED": return "#D93F3F"
        }
        return "#66758C"
    }
    function statusLabel(s) {
        switch (s) {
        case "ALL": return "All"
        case "PENDING": return "Pending"
        case "PROCESSING": return "Processing"
        case "DISPATCHED": return "Dispatched"
        case "COMPLETED": return "Completed"
        case "REJECTED": return "Rejected"
        }
        return s
    }
    function priorityColor(p) { return p === "Urgent" ? "#B4441C" : "#68716C" }
    function money(v) {
        var n = Number(v) || 0
        return "₹ " + n.toLocaleString(Qt.locale("en_IN"), "f", 2)
    }

    // "2026-12-01" -> "01 Dec 2026"
    function fmtDate(iso) {
        if (!iso) return ""
        var p = String(iso).substring(0, 10).split("-")
        if (p.length !== 3) return iso
        var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        return p[2] + " " + months[parseInt(p[1], 10) - 1] + " " + p[0]
    }
    // UTC timestamp from the server -> local date and time
    function fmtDateTime(iso) {
        if (!iso) return ""
        var d = new Date(iso)
        return isNaN(d.getTime()) ? iso : Qt.formatDateTime(d, "dd MMM yyyy, hh:mm")
    }
    function query(params) {
        var parts = []
        for (var k in params) {
            var v = params[k]
            if (v !== undefined && v !== null && v !== "" && v !== 0)
                parts.push(encodeURIComponent(k) + "=" + encodeURIComponent(v))
        }
        return parts.length ? "?" + parts.join("&") : ""
    }
    function csvCell(v) {
        var s = v === undefined || v === null ? "" : String(v)
        return /[",\n]/.test(s) ? '"' + s.replace(/"/g, '""') + '"' : s
    }
}
