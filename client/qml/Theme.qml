pragma Singleton
import QtQuick

// Colours, formatting helpers and the app-wide toast signal.
QtObject {
    readonly property color navy: "#0D2440"
    readonly property color navy2: "#163A63"
    readonly property color primary: "#1463C8"
    readonly property color accent: "#F28C28"
    readonly property color bg: "#F2F5FA"
    readonly property color card: "#FFFFFF"
    readonly property color text: "#14213D"
    readonly property color muted: "#66758C"
    readonly property color line: "#E1E7F0"
    readonly property color good: "#1E9E61"
    readonly property color bad: "#D93F3F"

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
    function priorityColor(p) { return p === "Urgent" ? "#D93F3F" : p === "High" ? "#E08A00" : "#66758C" }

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
