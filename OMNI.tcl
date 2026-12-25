#!/usr/bin/env tclsh
# omni.tcl v1.7 - Multipurpose Tcl utility script
# Author: MugshotMaterial @ DALnet
#
# Changelog:
#   v1.5 (2026-12-20) - curl-based HTTPS, #your-chan bind guard, IRCCloud :shortcode: emojis, CLI entrypoint.

namespace eval ::omni {
    variable version "v1.7"
    variable allowed_chan "#karachiwars"
    variable user_agent "Mozilla/5.0 (X11; Linux x86_64) omni.tcl/1.7"
    variable timeout_sec 15

    # AI coding assistant config (override via env vars or edit directly below)
    variable ai_url   [expr {[info exists ::env(OMNI_AI_URL)]   ? $::env(OMNI_AI_URL)   : "AI-URL-CHATGPT/GROQ/ETC"}]
    variable ai_key   [expr {[info exists ::env(OMNI_AI_KEY)]   ? $::env(OMNI_AI_KEY)   : "YOUR-API-KEY"}]
    variable ai_model [expr {[info exists ::env(OMNI_AI_MODEL)] ? $::env(OMNI_AI_MODEL) : "API-MODEL"}]
}

proc ::omni::url_encode {str} {
    set bytes [encoding convertto utf-8 $str]
    set out ""
    binary scan $bytes cu* vals
    foreach v $vals {
        set ch [format %c $v]
        if {[string match {[A-Za-z0-9\-_.~]} $ch]} {
            append out $ch
        } else {
            append out [format "%%%02X" $v]
        }
    }
    return $out
}

proc ::omni::html_unescape {str} {
    set map {
        &amp; & &lt; < &gt; > &quot; \" &#39; ' &apos; ' &nbsp; { }
    }
    set str [string map $map $str]
    regsub -all {&#([0-9]+);} $str {[format %c \1]} str
    regsub -all -nocase {&#x([0-9a-f]+);} $str {[format %c 0x\1]} str
    return [subst -novariables $str]
}

proc ::omni::json_escape {str} {
    set map {
        \\ \\\\
        \" \\\"
        \n \\n
        \r \\r
        \t \\t
    }
    return [string map $map $str]
}

proc ::omni::json_get_string {json key} {
    set pattern [string map [list @KEY@ $key] {"@KEY@"\s*:\s*"((?:\\.|[^"\\])*)"}]
    if {[regexp $pattern $json -> val]} {
        set val [string map {\\n " " \\r "" \\t " " \\/ / \\\" \" \\\\ \\} $val]
        return [::omni::html_unescape $val]
    }
    return ""
}

proc ::omni::http_get {url {max_redirects 5}} {
    variable user_agent
    variable timeout_sec

    if {[catch {
        exec curl -sSL --max-redirs $max_redirects \
            --max-time $timeout_sec \
            -A $user_agent \
            $url
    } body]} {
        return -code error ":x: HTTP error: $body"
    }
    return $body
}

proc ::omni::http_post_json {url headers_dict body} {
    variable timeout_sec

    set cmd [list curl -sS --max-time $timeout_sec \
        -X POST \
        -H "Content-Type: application/json; charset=utf-8"]

    dict for {k v} $headers_dict {
        lappend cmd -H "${k}: ${v}"
    }

    lappend cmd --data-binary @- $url

    set chan [open "|$cmd" r+]
    fconfigure $chan -encoding utf-8 -translation binary
    puts -nonewline $chan [encoding convertto utf-8 $body]
    flush $chan
    chan close $chan write
    set resp [read $chan]
    if {[catch {close $chan} err]} {
        return -code error ":x: HTTP POST error: $err $resp"
    }
    return $resp
}

# 1. YouTube video title (oEmbed first, HTML fallback)
proc ::omni::cmd_yt {input} {
    set input [string trim $input]
    if {$input eq ""} { return ":information_source: Usage: .yt <url-or-id>" }

    if {[regexp {^[A-Za-z0-9_-]{11}$} $input]} {
        set url "https://www.youtube.com/watch?v=$input"
    } else {
        set url $input
    }

    set oembed "https://www.youtube.com/oembed?url=[::omni::url_encode $url]&format=json"
    if {![catch {::omni::http_get $oembed} json]} {
        set title [::omni::json_get_string $json "title"]
        set author [::omni::json_get_string $json "author_name"]
        if {$title ne ""} {
            return [expr {$author ne "" ? ":tv: YouTube: $title :clapper: (by $author)" : ":tv: YouTube: $title"}]
        }
    }

    set html [::omni::http_get $url]
    if {[regexp -nocase {<title>(.*?)</title>} $html -> raw_title]} {
        set clean [string trim [regsub -all {\s+} [::omni::html_unescape $raw_title] " "]]
        return ":tv: YouTube: $clean"
    }
    return ":warning: YouTube: could not extract title."
}

# 2. Weather via wttr.in (uses curl/8.0 User-Agent so wttr.in returns plain text instead of HTML)
proc ::omni::cmd_weather {location} {
    variable timeout_sec
    set location [string trim $location]
    if {$location eq ""} { return ":information_source: Usage: .weather <location>" }
    set q [::omni::url_encode $location]
    set url "https://wttr.in/${q}?format=%l:+%t+(feels+%f),+humidity+%h,+wind+%w"
    if {[catch {
        exec curl -sSL --max-redirs 5 --max-time $timeout_sec -A "curl/8.0" $url
    } out]} {
        return ":x: Weather error: $out"
    }
    set out [string trim $out]
    if {$out eq "" || [string match -nocase "*<!DOCTYPE*" $out]} {
        return ":warning: Weather service returned an unexpected response."
    }
    return ":partly_sunny: Weather -> :round_pushpin: $out"
}

# 3. Web search (DuckDuckGo Instant Answer API)
proc ::omni::cmd_google {query} {
    set query [string trim $query]
    if {$query eq ""} { return ":information_source: Usage: .google <query>" }
    set q [::omni::url_encode $query]
    set url "https://api.duckduckgo.com/?q=${q}&format=json&no_html=1&skip_disambig=1"
    set json [::omni::http_get $url]

    set heading [::omni::json_get_string $json "Heading"]
    set abstract [::omni::json_get_string $json "AbstractText"]
    set src_url [::omni::json_get_string $json "AbstractURL"]

    if {$abstract ne ""} {
        set snippet [string range $abstract 0 260]
        if {[string length $abstract] > 260} { append snippet "..." }
        return ":mag: Search ($heading): $snippet [expr {$src_url ne {} ? ":link: $src_url" : ""}]"
    }
    return ":warning: Search: no instant summary for '$query'."
}

# 4. Wikipedia summary
proc ::omni::cmd_wiki {topic} {
    set topic [string trim $topic]
    if {$topic eq ""} { return ":information_source: Usage: .wiki <topic>" }
    set slug [::omni::url_encode [string map {" " _} $topic]]
    set url "https://en.wikipedia.org/api/rest_v1/page/summary/${slug}"
    set json [::omni::http_get $url]
    set title [::omni::json_get_string $json "title"]
    set extract [::omni::json_get_string $json "extract"]
    if {$extract eq ""} { return ":warning: Wiki: no summary found for '$topic'." }
    set snippet [string range $extract 0 300]
    if {[string length $extract] > 300} { append snippet "..." }
    return ":books: Wiki — $title: $snippet"
}

# 5. Dictionary definition
proc ::omni::cmd_define {word} {
    set word [string trim $word]
    if {$word eq ""} { return ":information_source: Usage: .define <word>" }
    set url "https://api.dictionaryapi.dev/api/v2/entries/en/[::omni::url_encode $word]"
    set json [::omni::http_get $url]
    set def [::omni::json_get_string $json "definition"]
    if {$def eq ""} { return ":warning: Define: no definition found for '$word'." }
    return ":book: Define ($word): $def"
}

# 6. Safe math calculator
proc ::omni::cmd_calc {expr_str} {
    set expr_str [string trim $expr_str]
    if {$expr_str eq ""} { return ":information_source: Usage: .calc <expression>" }
    if {![regexp {^[0-9+\-*/().%\s^eE,a-zA-Z]+$} $expr_str]} {
        return ":warning: Calc: invalid characters."
    }
    if {[regexp {[\[\];\$\\]} $expr_str]} {
        return ":no_entry: Calc: disallowed syntax."
    }
    if {[catch {expr $expr_str} res]} {
        return ":x: Calc error: $res"
    }
    return ":abacus: Calc: $expr_str = $res"
}

# 7. URL shortener (TinyURL)
proc ::omni::cmd_shorten {url} {
    set url [string trim $url]
    if {$url eq ""} { return ":information_source: Usage: .shorten <url>" }
    set api "https://tinyurl.com/api-create.php?url=[::omni::url_encode $url]"
    return ":scissors: Short: :link: [string trim [::omni::http_get $api]]"
}

# 8. IP / host geolocation lookup
proc ::omni::cmd_ip {{target ""}} {
    set target [string trim $target]
    set path [expr {$target eq "" ? "" : "/[::omni::url_encode $target]"}]
    set json [::omni::http_get "http://ip-api.com/json${path}"]
    set query [::omni::json_get_string $json "query"]
    set city [::omni::json_get_string $json "city"]
    set country [::omni::json_get_string $json "country"]
    set isp [::omni::json_get_string $json "isp"]
    return ":globe_with_meridians: IP $query: :round_pushpin: $city, $country (ISP: $isp)"
}

# 9. Hash generator (sha256 / md5 via openssl fallback)
proc ::omni::cmd_hash {algo args} {
    set algo [string tolower $algo]
    set text [join $args " "]
    if {$algo ni {md5 sha1 sha256 sha512} || $text eq ""} {
        return ":information_source: Usage: .hash <md5|sha1|sha256|sha512> <text>"
    }
    set chan [open "|openssl dgst -$algo -r" r+]
    puts -nonewline $chan $text
    flush $chan
    chan close $chan write
    set line [string trim [read $chan]]
    close $chan
    set digest [lindex [split $line] 0]
    return ":lock: [string toupper $algo]: $digest"
}

# 10. Current UTC & local time
proc ::omni::cmd_time {{tz_offset ""}} {
    set now [clock seconds]
    set local [clock format $now -format "%Y-%m-%d %H:%M:%S %Z"]
    set utc [clock format $now -gmt 1 -format "%Y-%m-%d %H:%M:%S UTC"]
    return ":clock3: Time: $local | :earth_americas: $utc"
}

# 11. AI coding assistant (OpenAI-compatible / Groq / Ollama / OpenRouter)
proc ::omni::cmd_code {prompt} {
    variable ai_url
    variable ai_key
    variable ai_model

    set prompt [string trim $prompt]
    if {$prompt eq ""} {
        return ":information_source: Usage: .code <coding question>"
    }

    set system_msg "You are a concise coding assistant for IRC and CLI users. Give accurate, copy-pasteable answers, keep explanations brief, and avoid multi-paragraph fluff."
    set payload [format {
        {
            "model": "%s",
            "temperature": 0.2,
            "max_tokens": 350,
            "messages": [
                {"role": "system", "content": "%s"},
                {"role": "user", "content": "%s"}
            ]
        }
    } [::omni::json_escape $ai_model] [::omni::json_escape $system_msg] [::omni::json_escape $prompt]]

    set headers [dict create "Accept" "application/json"]
    if {$ai_key ne ""} {
        dict set headers "Authorization" "Bearer $ai_key"
    }

    set raw [::omni::http_post_json $ai_url $headers $payload]

    set content [::omni::json_get_string $raw "content"]
    if {$content ne ""} {
        set clean [string trim [regsub -all {\s+} $content " "]]
        if {[string length $clean] > 420} {
            set clean "[string range $clean 0 417]..."
        }
        return ":robot_face: $clean"
    }

    set errmsg [::omni::json_get_string $raw "message"]
    if {$errmsg ne ""} {
        return ":x: $errmsg"
    }

    set snippet [string range [string trim [regsub -all {\s+} $raw " "]] 0 220]
    return ":warning: could not parse response. Raw: $snippet"
}

proc ::omni::dispatch {cmd rest} {
    set cmd [string trimleft [string tolower $cmd] "."]
    switch -- $cmd {
        yt      { ::omni::cmd_yt $rest }
        weather { ::omni::cmd_weather $rest }
        google  -
        search  { ::omni::cmd_google $rest }
        wiki    { ::omni::cmd_wiki $rest }
        define  { ::omni::cmd_define $rest }
        calc    { ::omni::cmd_calc $rest }
        shorten { ::omni::cmd_shorten $rest }
        ip      { ::omni::cmd_ip $rest }
        hash    {
            set algo [lindex $rest 0]
            set tail [lrange $rest 1 end]
            ::omni::cmd_hash $algo {*}$tail
        }
        time    { ::omni::cmd_time $rest }
        code    -
        ai      { ::omni::cmd_code $rest }
        help    -
        ""      {
            return ":toolbox: Commands: :tv: .yt | :partly_sunny: .weather | :mag: .google | :books: .wiki | :book: .define | :abacus: .calc | :scissors: .shorten | :globe_with_meridians: .ip | :lock: .hash | :clock3: .time | :robot_face: .code"
        }
        default { return ":question: Unknown command '.$cmd'. Try: .help" }
    }
}

# --- Eggdrop Direct Dot-Prefix Binds (#karachiwars only) ---
if {[info commands bind] ne ""} {
    foreach {trigger target} {
        .yt      yt
        .weather weather
        .google  google
        .search  google
        .wiki    wiki
        .define  define
        .calc    calc
        .shorten shorten
        .ip      ip
        .hash    hash
        .time    time
        .code    code
        .ai      code
        .help    help
    } {
        bind pub - $trigger [list ::omni::egg_pub $target]
    }
    putlog "omni.tcl $::omni::version by MugshotMaterial @ DALnet"
}

proc ::omni::egg_pub {cmd nick uhost hand chan text} {
    variable allowed_chan
    if {![string equal -nocase $chan $allowed_chan]} {
        return
    }
    if {[catch {::omni::dispatch $cmd $text} out]} {
        putserv "PRIVMSG $chan :$out"
    } else {
        putserv "PRIVMSG $chan :$out"
    }
}

# CLI entrypoint
if {[info exists argv0] && [file tail [info script]] eq [file tail $argv0]} {
    set cmd [lindex $argv 0]
    set rest [join [lrange $argv 1 end] " "]
    if {[catch {::omni::dispatch $cmd $rest} result]} {
        puts stderr ":x: Error: $result"
        exit 1
    }
    puts $result
}
