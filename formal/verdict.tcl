# formal/verdict.tcl - shared prove / classify / report / exit tail.
#
# Sourced by formal/drive.tcl after the design is analyzed, elaborated, clocked
# and reset. This file only knows how to prove, classify the result, and decide
# pass/fail. Every tool-specific operation goes through the backend:: contract.
#
# CALLER CONTRACT:
#   HWPQ_MODULE          module name, used in the verdict banner.        Required
#   HWPQ_OUTDIR (env)    where run.sh wants artifacts; defaults to formal/
#   HWPQ_ALLOW_BOUNDED   1 = accept bounded_proven asserts.            Default 0
#   HWPQ_EXPECT_CEX      list of assert leaf-names expected to fail. A listed
#                        property that proves fails the run; one that produces
#                        a cex passes.                                 Default {}
#   HWPQ_HELPERS         stages of assert leaf-names, proven in order and each then assumed
#                        while the rest is proven.                    Default {}
#
# VERSION SENSITIVITY:
#   Property-table filter syntax and status spellings shift between tool
#   releases. That variation is the backend's problem, not this file's: every
#   query here goes through backend::property_list, and a failure to query is a
#   hard error (exit 2), never "nothing found". If a query errors, the backend
#   is the thing to fix.

if {![info exists HWPQ_MODULE]} {
    puts "FORMAL ERROR: caller did not set HWPQ_MODULE before sourcing verdict.tcl"
    exit 2
}
if {![info exists HWPQ_ALLOW_BOUNDED]} { set HWPQ_ALLOW_BOUNDED 0 }
if {![info exists HWPQ_EXPECT_CEX]}    { set HWPQ_EXPECT_CEX    {} }
if {![info exists HWPQ_HELPERS]}       { set HWPQ_HELPERS       {} }


# hwpq_plist - query the property table, hard-failing on a query error.
proc hwpq_plist {type statuses} {
    if {[catch {set res [backend::property_list $type $statuses]} err]} {
        puts "FORMAL ERROR: backend::property_list failed for type {$type} status {$statuses}"
        puts "FORMAL ERROR: $err"
        puts "FORMAL ERROR: see VERSION SENSITIVITY in formal/verdict.tcl"
        exit 2
    }
    return $res
}

# hwpq_leaf - the bare property name out of a full property path.
#
# Properties are reported as <task>::<module>.<inst>.<generate>.<name>, which is
# dot-separated. `file tail` splits on "/" and so returns the whole string
# untouched, so an HWPQ_EXPECT_CEX entry could then never match anything.
proc hwpq_leaf {p} {
    return [lindex [split $p .] end]
}

# hwpq_multiple_driven_gate - refuse to prove against a multiply-driven design.
#
# The tool resolves a variable with two drivers itself, so a memory written from two `always`
# blocks holds contents the tool chose, and every property that reads it is decided against
# them. Runs before proving.
proc hwpq_multiple_driven_gate {} {
    puts "\n=== multiple-driver check ======================================"
    if {[catch {set md [backend::design_info multiple_driven]} err]} {
        puts "FORMAL ERROR: backend::design_info multiple_driven failed"
        puts "FORMAL ERROR: $err"
        puts "FORMAL ERROR: see VERSION SENSITIVITY in formal/verdict.tcl"
        exit 2
    }
    if {[llength $md] == 0} {
        puts "    none - every signal has a single driver."
        return
    }
    puts "    MULTIPLY-DRIVEN SIGNALS ([llength $md]):"
    foreach sig $md { puts "        $sig" }
    puts ""
    puts "    The tool resolves these drivers itself, so their values are NOT"
    puts "    the ones the RTL computes. Any property that reads them is decided"
    puts "    against contents the tool chose. Do not prove, do not report, and"
    puts "    do NOT treat a counterexample from such a run as a design defect."
    puts ""
    puts "    Search the elaboration log above for the multiple-driver warnings"
    puts "    to see both drivers and the bit count. The usual cause is a RAM"
    puts "    model with one always block per port: write each RAM array from one"
    puts "    process outside SYNTHESIS, and split its ports only under it."
    puts "    See \"When a run fails\" in formal/docs/README.md."
    puts ""
    puts "    RESULT: FAIL"
    puts ""
    exit 1
}

# hwpq_blackbox_gate - refuse to prove against a design with black-boxed logic, whose outputs
# are free. Tools black-box some operators on their own, such as a modulus by a constant that
# is not a power of two; a backend must disable that at elaboration.
proc hwpq_blackbox_gate {} {
    puts "\n=== black-box check ============================================"
    if {[catch {set bb [backend::design_info blackbox]} err]} {
        puts "FORMAL ERROR: backend::design_info blackbox failed"
        puts "FORMAL ERROR: $err"
        exit 2
    }
    if {[llength $bb] == 0} {
        puts "    none - all logic is modelled."
        return
    }
    puts "    BLACK-BOXED INSTANCES ([llength $bb]):"
    foreach inst $bb { puts "        $inst" }
    puts ""
    puts "    Their outputs are free. Do not prove, do not report, and do not"
    puts "    treat a counterexample from such a run as a design defect."
    puts ""
    puts "    RESULT: FAIL"
    puts ""
    exit 1
}

# hwpq_elab_gate - stop if a build step failed.
#
# drive.tcl calls this after analyze and after elaborate, not only from
# hwpq_prove_and_exit: a design that did not elaborate has no clock or reset to
# declare, and the tool's own error from trying would end the run before this
# could say why.
#
# The "ELABORATION FAILED:" line is what regress.sh keys an elaboration-failure
# row on, in place of the tool's own diagnostic. It counts failed build steps,
# not bad source sites: sites are the tool's to report and are not portably
# countable, so a source-error count and a build-step count can legitimately
# disagree.
proc hwpq_elab_gate {} {
    if {[catch {set n [backend::elab_errors]} err]} {
        puts "FORMAL ERROR: backend::elab_errors failed: $err"
        exit 2
    }
    if {$n > 0} {
        puts "\n=== elaboration ================================================"
        puts "    ELABORATION FAILED: $n build step(s) reported errors."
        puts "    The model was not built, so there is nothing to prove. The"
        puts "    tool's own diagnostics are in the log above."
        puts "\n    RESULT: FAIL\n"
        exit 1
    }
}

# hwpq_prove_helpers - prove each stage of helper asserts, then assume it before the next;
# exits 1 unless every one proves. Each name must match an assert, so a misspelt helper cannot
# drop out unnoticed. A later stage may need an earlier one assumed to close.
proc hwpq_prove_helpers {stages} {
    if {[llength $stages] == 0} { return }
    puts "\n=== helpers ===================================================="
    foreach stage $stages { hwpq_prove_stage $stage }
}

proc hwpq_prove_stage {helpers} {
    # A helper is open (not yet proved, by any spelling), already proven, or refuted. Only the
    # open ones are proved here; a refuted one fails the stage before anything is proved.
    set open    [concat [hwpq_plist assert {unprocessed}] \
                        [hwpq_plist assert {undetermined unknown bounded_proven bounded}]]
    set done    [hwpq_plist assert {proven}]
    set refuted [hwpq_plist assert {cex error}]
    set props {}
    set assume {}
    set failed {}
    foreach want $helpers {
        set hit 0
        foreach p [lsort -unique [concat $open $done $refuted]] {
            if {[hwpq_leaf $p] ne $want} { continue }
            set hit 1
            if {[lsearch -exact $refuted $p] >= 0} {
                lappend failed $p
            } elseif {[lsearch -exact $done $p] >= 0} {
                lappend assume $p
            } else {
                lappend props $p
            }
        }
        if {!$hit} {
            puts "FORMAL ERROR: helper '$want' matches no assert that is open, proven or refuted;"
            puts "FORMAL ERROR: check the name, then the tool's status for that assert"
            exit 2
        }
    }
    if {[llength $failed] == 0 && [llength $props] > 0} {
        backend::prove_list $props
        set proven [hwpq_plist assert {proven}]
        foreach p $props {
            if {[lsearch -exact $proven $p] < 0} { lappend failed $p } else { lappend assume $p }
        }
    }
    if {[llength $failed] > 0} {
        hwpq_group "helpers NOT proven" $failed
        puts "    A helper is assumed only once proven; nothing else was proved."
        puts "\n    RESULT: FAIL\n"
        exit 1
    }
    puts "    [llength $assume] helper asserts proven; assuming them."
    backend::assume_proven $assume
}

proc hwpq_group {label items} {
    if {[llength $items] == 0} { return }
    puts "    $label ([llength $items]):"
    foreach p $items { puts "        $p" }
}

# hwpq_prove_and_exit - prove everything, print a verdict, exit 0/1/2.
#
#   0  every assert proven (or an expected cex fired); every cover reachable
#   1  a real proof failure - unexpected cex, missing expected cex, a helper
#      not proven, undetermined, unreachable cover, bounded-only with
#      ALLOW_BOUNDED=0, an elaboration error, a multiply-driven design or
#      black-boxed logic (all checked before proving)
#   2  the script itself could not run

proc hwpq_prove_and_exit {} {
    global HWPQ_MODULE HWPQ_ALLOW_BOUNDED HWPQ_EXPECT_CEX HWPQ_HELPERS

    # Model gates before proving; each exits 1 on its own.
    hwpq_elab_gate
    hwpq_multiple_driven_gate
    hwpq_blackbox_gate

    # assumption sanity
    puts "\n=== assumption check ==========================================="
    if {[catch {backend::assumption_status} err]} {
        puts "    NOTE: assumption conflict check unavailable here ($err)"
        puts "    NOTE: falling back on the cover set to detect vacuity."
    }

    hwpq_prove_helpers $HWPQ_HELPERS

    # prove
    puts "\n=== prove ======================================================"
    backend::prove_all

    # classify
    # Each query passes several spellings so one rename cannot silently drop a
    # whole failure category.
    set a_cex     [hwpq_plist assert {cex}]
    set a_undet   [hwpq_plist assert {undetermined unknown error}]
    set a_bounded [hwpq_plist assert {bounded_proven bounded}]
    set a_proven  [hwpq_plist assert {proven}]
    set c_unreach [hwpq_plist cover  {unreachable}]
    set c_undet   [hwpq_plist cover  {undetermined unknown}]
    set c_ok      [hwpq_plist cover  {covered proven}]

    # expected-cex bookkeeping
    set unexpected_cex {}
    set missing_cex    {}
    foreach p $a_cex {
        if {[lsearch -exact $HWPQ_EXPECT_CEX [hwpq_leaf $p]] < 0} {
            lappend unexpected_cex $p
        }
    }
    foreach want $HWPQ_EXPECT_CEX {
        set hit 0
        foreach p $a_cex { if {[hwpq_leaf $p] eq $want} { set hit 1 } }
        if {!$hit} { lappend missing_cex $want }
    }

    # verdict
    puts "\n=== $HWPQ_MODULE verdict ======================================="
    puts "    asserts: [llength $a_proven] proven, [llength $a_cex] cex,\
[llength $a_bounded] bounded, [llength $a_undet] undetermined"
    puts "    covers : [llength $c_ok] reachable, [llength $c_unreach] UNREACHABLE,\
[llength $c_undet] undetermined"
    if {[llength $HWPQ_EXPECT_CEX] > 0} {
        puts "    expecting cex from: $HWPQ_EXPECT_CEX"
    }

    hwpq_group "unexpected counterexamples"       $unexpected_cex
    hwpq_group "expected cex that did NOT fire"   $missing_cex
    hwpq_group "undetermined asserts"             $a_undet
    hwpq_group "bounded-only asserts"             $a_bounded
    hwpq_group "UNREACHABLE covers"               $c_unreach
    hwpq_group "undetermined covers"              $c_undet

    if {[llength $c_unreach] > 0} {
        puts ""
        puts "    An unreachable cover means an assumption over-constrains the"
        puts "    design, so every 'proven' above it is vacuous. Fix the assumptions"
        puts "    first; do not raise effort, and do not report this run."
    }

    set fail 0
    if {[llength $unexpected_cex] > 0} { set fail 1 }
    if {[llength $missing_cex]    > 0} { set fail 1 }
    if {[llength $a_undet]        > 0} { set fail 1 }
    if {[llength $c_unreach]      > 0} { set fail 1 }
    if {[llength $c_undet]        > 0} { set fail 1 }
    if {[llength $a_bounded] > 0 && !$HWPQ_ALLOW_BOUNDED} { set fail 1 }

    # An empty assert table means the bind never attached: green by vacuum.
    if {[llength $a_proven] == 0 && [llength $a_cex] == 0 &&
        [llength $a_bounded] == 0 && [llength $a_undet] == 0} {
        puts ""
        puts "    NO ASSERTS FOUND. The bind almost certainly did not attach."
        puts "    Check the module name in formal/bind/<module>_bind.sv and"
        puts "    that the bind file was listed as a source in the .cfg."
        set fail 1
    }

    # artifacts
    # The summary lands in the run's output directory, beside its log; formal/ when invoked
    # outside run.sh.
    set outdir "formal"
    set sname  "${HWPQ_MODULE}_summary.txt"
    if {[info exists ::env(HWPQ_OUTDIR)] && $::env(HWPQ_OUTDIR) ne ""} {
        set outdir $::env(HWPQ_OUTDIR)
        set sname  "summary.txt"
    }
    catch { backend::report $outdir $sname }

    if {$fail} { puts "\n    RESULT: FAIL\n" ; exit 1 }
    puts "\n    RESULT: PASS\n"
    exit 0
}
