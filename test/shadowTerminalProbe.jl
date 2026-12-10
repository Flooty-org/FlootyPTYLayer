# shadowTerminalProbe.jl - verify the server-side shadow terminal model.
# Run as a script:
#   julia --startup-file=no --project=. test/shadowTerminalProbe.jl
using Pkg
if Base.identify_package("FlootyPTYLayer") === nothing
    Pkg.develop(; path = dirname(@__DIR__), io = devnull)
end

using FlootyPTYLayer
const S = FlootyPTYLayer.ShadowTerminal

failures = String[]
function check(name::String, ok::Bool)
    println(ok ? "PASS  " : "FAIL  ", name)
    ok || push!(failures, name)
end

function term(cols, rows, input)
    t = S.ShadowTerm(cols, rows)
    S.shadowFeed!(t, input)
    return t
end

let t = term(20, 4, "hello")
    check("plain text lands on row 0", S.shadowLines(t)[1] == "hello")
    check("cursor advances", S.shadowCursor(t).col == 5)
end

let t = term(20, 4, "ab\r\ncd")
    ls = S.shadowLines(t)
    check("CRLF starts a new row", ls[1] == "ab" && ls[2] == "cd")
    check("cursor on row 1", S.shadowCursor(t).row == 1)
end

let t = term(20, 4, "\e[2;5HXY")
    check("CUP addresses row 1 col 4", S.shadowLines(t)[2] == "    XY")
end

let t = term(20, 4, "abcdef\e[1;3H")
    check("CUP moves cursor back", S.shadowCursor(t).col == 2)
end

let t = term(20, 4, "abcdef\e[2J")
    check("ED 2 clears the screen", all(isempty, S.shadowLines(t)))
end

let t = term(20, 4, "abcdef\e[1;4H\e[K")
    check("EL 0 erases to end of line", S.shadowLines(t)[1] == "abc")
end

let t = term(20, 4, "abcdef\e[1;4H\e[1K")
    check("EL 1 erases to start of line", S.shadowLines(t)[1] == "    ef")
end

let t = term(20, 4, "\e[31mR\e[0mN")
    check("SGR 31 sets fg=1", S.getcell(t.grid, 0, 0).fg == 1)
    check("SGR 0 resets fg", S.getcell(t.grid, 0, 1).fg == S.DEFAULT_COLOR)
end

let t = term(20, 4, "\e[1mB\e[22mN")
    check("SGR 1 sets bold", S.isbold(S.getcell(t.grid, 0, 0)))
    check("SGR 22 clears bold", !S.isbold(S.getcell(t.grid, 0, 1)))
end

let t = term(5, 3, "abcdefgh")
    ls = S.shadowLines(t)
    check("autowrap continues on next row", ls[1] == "abcde" && ls[2] == "fgh")
end

let t = term(10, 3, "a\r\nb\r\nc\r\nd")
    ls = S.shadowLines(t)
    check("scrolling drops the top row", ls[1] == "b" && ls[3] == "d")
end

let t = term(10, 4, "1\r\n2\r\n3\r\n4")
    S.shadowResize!(t, 6, 2)
    check("resize changes row count", length(S.shadowLines(t)) == 2)
    check("resize changes col count", t.cols == 6)
end

let t = term(20, 4, "\e[2;3r")
    check("DECSTBM sets scroll region", t.scroll_top == 1 && t.scroll_bottom == 2)
end

# ---- DECSTBM interplay with origin mode -----------------------------------

let t = term(20, 6, "\e[5;3H\e[2;4r")
    check("DECSTBM homes the cursor to 0,0", t.cur_row == 0 && t.cur_col == 0)
end

let t = term(20, 6, "\e[?6h\e[5;3H\e[2;4r")
    check("DECSTBM homes to the region top with DECOM on",
          t.cur_row == 1 && t.cur_col == 0 && t.origin_mode)
end

let t = term(20, 6, "\e[2;4r\e[1;0r")
    check("DECSTBM 1;0r resets the full region",
          t.scroll_top == 0 && t.scroll_bottom == 5)
    check("DECSTBM reset homes the cursor", t.cur_row == 0 && t.cur_col == 0)
end

let t = term(20, 6, "\e[2;4r\e[r")
    check("bare DECSTBM resets the full region",
          t.scroll_top == 0 && t.scroll_bottom == 5)
end

let t = term(20, 6, "\e[5;3H\e[4;2r")
    check("invalid DECSTBM is ignored",
          t.scroll_top == 0 && t.scroll_bottom == 5 &&
          t.cur_row == 4 && t.cur_col == 2)
end

# ---- DECSC/DECRC and the CSI s/u aliases ----------------------------------

let t = term(20, 4, "\e[31;44;1mA\e7\e[0mB\e8C")
    a = S.getcell(t.grid, 0, 0)
    c = S.getcell(t.grid, 0, 1)
    check("DECRC restores fg", c.fg == 1)
    check("DECRC restores bg", c.bg == 4)
    check("DECRC restores SGR flags", S.isbold(c))
    check("DECRC restores the saved column",
          a.char == UInt32('A') && c.char == UInt32('C'))
end

let t = term(20, 4, "\e[32m\e[2;3H\e[s\e[0m\e[1;1H\e[uX")
    x = S.getcell(t.grid, 1, 2)
    check("CSI s/u aliases DECSC/DECRC (position)", x.char == UInt32('X'))
    check("CSI u restores SGR", x.fg == 2)
end

let t = term(20, 4, "\e[2;4r\e[?6h\e7\e[?6l\e8\e[1;1H")
    check("DECRC does not restore origin mode", t.cur_row == 0)
end

let t = term(20, 4, "\e[?7l\e7\e[?7h\e8abcdefghijklmnopqrstuvwxyz")
    check("DECRC does not restore autowrap", S.shadowLines(t)[2] == "uvwxyz")
end

# ---- DECSTR soft reset ------------------------------------------------------

let t = term(20, 6, "\e[2;4r\e[?6h\e[?7l\e[?25l\e[31;1mAB\e[!pC")
    row, col = t.cur_row, t.cur_col
    check("DECSTR resets margins", t.scroll_top == 0 && t.scroll_bottom == 5)
    check("DECSTR clears origin mode", !t.origin_mode)
    check("DECSTR re-enables autowrap", t.autowrap)
    check("DECSTR shows the cursor", t.cursor_visible)
    c = S.getcell(t.grid, row, col - 1)
    check("DECSTR resets SGR", c.fg == S.DEFAULT_COLOR && !S.isbold(c))
    check("DECSTR keeps the screen content", S.shadowLines(t)[2] == "ABC")
    check("DECSTR leaves the cursor in place", row == 1 && col == 3)
end

let t = term(20, 6, "\e[31m\e[3;3H\e7\e[!p\e8X")
    x = S.getcell(t.grid, 0, 0)
    check("DECSTR clears the saved cursor (position)", x.char == UInt32('X'))
    check("DECSTR clears the saved cursor (SGR)", x.fg == S.DEFAULT_COLOR)
end

let t = term(20, 3, "\e[31m\e[2;2H\e7\ec\e8X")
    x = S.getcell(t.grid, 0, 0)
    check("RIS clears the saved cursor (position)", x.char == UInt32('X'))
    check("RIS clears the saved cursor (SGR)", x.fg == S.DEFAULT_COLOR)
end

# ---- 1049 saves and restores the main-screen cursor -----------------------

let t = term(10, 3, "m\e[?1049hALT\e[?1049lX")
    check("1049 restores the main cursor", S.shadowLines(t)[1] == "mX")
end

let t = term(10, 3, "\e[31mm\e[?1049hALT\e[?1049lX")
    check("1049 restores the main SGR", S.getcell(t.grid, 0, 1).fg == 1)
end

# ---- live PTY: the model tracks a real session ----------------------------

let s = startReplSession(`/bin/sh -i`; rows = 8, cols = 40, waitPrompt = false)
    id, e = registerAdoptedSession!(s)
    sleep(0.7)
    writeToPty(s.pty, Vector{UInt8}(codeunits("echo SHADOW_LIVE_OK\n")))
    sleep(0.7)
    txt = shadowTextFor(s)
    check("live PTY output reaches the shadow", occursin("SHADOW_LIVE_OK", txt))
    check("shadow row count matches winsize", length(shadowLinesFor(s)) == 8)
    check("entry accessor agrees with session accessor", shadowText(e) == txt)
    FlootyPTYLayer.handleTerminalResize(id, 4, 30)
    sleep(0.3)
    check("resize is tracked by the shadow", length(shadowLinesFor(s)) == 4)
    closeSession!(s)
end

println()
if isempty(failures)
    println("ALL SHADOW MODEL CHECKS PASSED")
else
    println(length(failures), " FAILURE(S):")
    foreach(f -> println("  - ", f), failures)
    exit(1)
end
let t = term(20, 4, "")
    S.shadowFeed!(t, "\e[41m")          # current bg is red
    S.shadowFeed!(t, "\e[2J")          # erase whole screen
    c = S.getcell(t.grid, 0, 0)
    check("BCE: erased cell carries current bg", c.bg == 1 && c.char == UInt32(0x20))
end

let t = term(10, 3, "main")
    S.shadowFeed!(t, "\e[?1049h")
    check("alt screen starts blank", all(isempty, S.shadowLines(t)))
    S.shadowFeed!(t, "ALT")
    check("alt screen shows writes", S.shadowLines(t)[1] == "ALT")
    S.shadowFeed!(t, "\e[?1049l")
    check("main screen is restored on exit", S.shadowLines(t)[1] == "main")
end

let t = term(10, 3, "m")
    S.shadowFeed!(t, "\e[?47h\e[?25l\e[?25h\e[?47l")
    check("47/25 alternate + cursor toggle roundtrip works",
          S.shadowLines(t)[1] == "m" && t.cursor_visible == true && !t.alt_active)
end
let t = term(20, 4, "\e[2;4r")          # scroll region rows 2..4
    S.shadowFeed!(t, "\e[?6h")          # origin mode: CUP relative to scroll region
    S.shadowFeed!(t, "\e[1;1H")         # should address scroll_top (row 1 1-based)
    check("DECOM: CUP 1,1 lands on scroll_top", t.cur_row == 1)
    S.shadowFeed!(t, "\e[?6l")          # back to absolute
    S.shadowFeed!(t, "\e[1;1H")
    check("DECOM off: CUP 1,1 lands on row 0", t.cur_row == 0)
end

let t = term(20, 4, "")
    S.shadowFeed!(t, "\e[41m")          # red bg
    S.shadowFeed!(t, "AB")
    S.shadowFeed!(t, "\e[K")            # erase to end of line in red bg
    cs = [S.getcell(t.grid, 0, c) for c in 2:9]
    check("BCE: EL keeps current bg", all(c -> c.bg == 1, cs))
end

println()
if isempty(failures)
    println("ALL SHADOW MODEL CHECKS PASSED")
    exit(0)
else
    println(length(failures), " FAILURE(S):")
    foreach(f -> println("  - ", f), failures)
    exit(1)
end
