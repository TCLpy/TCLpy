# rules.tcl - Robust Tcl DSL ruleset for tclpy & Lua

proc on_packet {} {
    set proto [packet protocol]
    set dport [packet dst_port]
    set src   [packet src]

    # Check for specific protocol alerts safely without raw payload string interpolation crashes
    if {$dport == 23} {
        alert "Legacy Telnet remote management session identified from $src" HIGH
    } elseif {$dport == 22} {
        log "SSH handshake activity observed from $src"
    }

    if {$proto eq "DNS"} {
        set q [packet dns_query]
        if {$q ne ""} {
            log "DNS Query processed: $q"
            if {[string length $q] > 30} {
                alert "Unusually long DNS query detected: $q" HIGH
            }
        }
    }
}

# Declarative security rules
rule telnet_detect {
    if {[packet dst_port] == 23} {
        alert "Legacy Telnet remote management session identified" HIGH
    }
}

rule web_traffic_monitor {
    if {[packet dst_port] == 80 || [packet dst_port] == 443} {
        log "Web traffic detected to [packet dst]"
    }
}
