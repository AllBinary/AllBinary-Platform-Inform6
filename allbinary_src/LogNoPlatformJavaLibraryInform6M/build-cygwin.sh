#!/usr/bin/env bash

# Own converter and runtime (2026-12): the Inform 6 files now come from the Inform 6 converter's own XSL (converter/inform6),
# not from the Goose output translated as said below, and the runtime class files in workinform6 J2SEForInform6LibraryInform6M are
# Inform 6 source (the Goose route that first made them is retired: planned_language_build/inform6/retired_goose_route).
# When retired (ownconv b34 2026-12-07) a rerun of that route gave 122 of the 126 live class files byte for byte; the live
# java/lang/String.inf, java/lang/Thread.inf and java/util/Calendar.inf differ and java/util/TimeZone.inf is not in live
# (the live runtime predates later Goose runtime additions): the live files are hand owned as they are (Tier 3 added
# java/util/TimeZone.inf and the Factor/Red/Ink runtime gap routines).
# Tier 3 (2026-12-08): the generator gets -clinits and the story file is run by GlulxInterpreter (JDK only, LLMToolsJavaLibraryM
# llmtools/inform6; no Glulx interpreter is installed): every static initializer runs, a reset line is printed for each one that
# left an exception, and the module needs the count line "Inform 6 static initializers run: " and interpreter exit 0.
# Compiles the Inform 6 files the Inform 6 converter generated with inform6 -G (Glulx). The Inform 6 files were once the Goose
# converter's output translated to Inform 6, so a project is one program like Goose: the hand written runtime, the Inform 6
# sources of the dependencies (META-INF/inform6/src of their jars) and this project are copied to one tree and
# Inform6ProgramGenerator writes jprogram.inf (class ids, the runtime, every file, String literal arrays, method
# dispatchers, field accessors, Main, and stubs for classes of dependencies Maven does not add, which are reported).
# inform6 compiles it to a story file, which GlulxInterpreter runs (Tier 3, see above).
# This project's sources are written to <output>/src.
# Arguments: source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags" artifactId fail_on_error

set -uo pipefail

export PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
export LC_ALL=C

source_dir="$(cygpath -u "$1")"
output_dir="$(cygpath -u "$2")"
object_dir="$(cygpath -u "$3")"
dependency_dir="$(cygpath -u "$4")"
runtime_dir="$(cygpath -u "$5")"
compiler="$(cygpath -u "$6")"
read -r -a compiler_flags <<< "$7"
artifact="$8"
fail_on_error="${9:-true}"
generator="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/src/main/java/org/allbinary/converter/inform6/Inform6ProgramGenerator.java"
runner="G:/mnt/bc/mydev/work/allbinary_src/LLMToolsJavaLibraryM/src/main/java/org/allbinary/llmtools/inform6/GlulxInterpreter.java"

if [ ! -d "$source_dir" ]; then
    echo "No Inform 6 sources: $source_dir"
    exit 0
fi

rm -rf "$output_dir" "$object_dir"
tree="$object_dir/tree"
mkdir -p "$output_dir/src" "$output_dir/modules/$artifact" "$tree"
cp -R "$source_dir/." "$output_dir/src/"
# The sources again under modules/<artifactId>: all dependency jars are unpacked into one folder, so a class two modules
# have (a platform variant and its No*/Null*/None* stub) is only told apart there
cp -R "$source_dir/." "$output_dir/modules/$artifact/"
cp -R "$runtime_dir/." "$tree/"
if [ -d "$dependency_dir/src" ]; then
    cp -R "$dependency_dir/src/." "$tree/"
fi
# A file more dependency modules have: the one of a module that is not a No*/Null*/None* stub, else the one with more
# functions (a superset satisfies code written against the smaller one), as for Goose
if [ -d "$dependency_dir/modules" ]; then
    perl -e '
        use strict;
        my ($modules, $target) = @ARGV;
        my %candidates;
        opendir(my $dir, $modules) or exit 0;
        my @names = sort grep { !/^\./ && -d "$modules/$_" } readdir($dir);
        closedir($dir);
        for my $module (@names) {
            my @stack = ("");
            while (@stack) {
                my $relative = shift @stack;
                my $path = $relative eq "" ? "$modules/$module" : "$modules/$module/$relative";
                if (-d $path) {
                    opendir(my $sub, $path) or next;
                    push @stack, map { $relative eq "" ? $_ : "$relative/$_" } grep { !/^\./ } readdir($sub);
                    closedir($sub);
                } elsif ($relative =~ /.inf$/) {
                    push @{$candidates{$relative}}, $module;
                }
            }
        }
        sub stub { return $_[0] =~ /^(No|Null|None)[A-Z]/ ? 1 : 0; }
        sub members {
            my ($file) = @_;
            open(my $in, "<", $file) or return 0;
            my $count = 0;
            while (my $line = <$in>) { $count++ if $line =~ /^\[ /; }
            close($in);
            return $count;
        }
        for my $relative (sort keys %candidates) {
            my @list = @{$candidates{$relative}};
            next if @list < 2;
            my $best = $list[0];
            for my $module (@list[1..$#list]) {
                my ($a, $b) = (stub($best), stub($module));
                if ($a != $b) {
                    $best = $module if $a;
                } elsif (members("$modules/$module/$relative") > members("$modules/$best/$relative")) {
                    $best = $module;
                }
            }
            print "Inform 6 duplicate file $relative: using $best (of @list)\n";
            system("cp", "$modules/$best/$relative", "$target/$relative");
        }
    ' "$dependency_dir/modules" "$tree"
fi
cp -R "$source_dir/." "$tree/"
echo "Inform 6 files: $(find "$source_dir" -type f -name '*.inf' | wc -l)"

# A deep project folder plus a deep package can pass the Windows 260 character path limit, so the program is made in a
# short temporary copy of the tree
short_tree="$(mktemp -d /tmp/i6XXXXXX)"
trap 'rm -rf "$short_tree"' EXIT
cp -R "$tree/." "$short_tree/"
cd "$short_tree" || exit 1
generated="$(java -Xmx2g "$generator" . jprogram.inf -clinits)" || { echo "$generated"; exit 1; }
echo "$generated"
# The classes the program has, so an optional dependency adder adds only classes no file defines
grep -h -o -E "^! j(class|interface) [A-Za-z0-9_]+" -r --include='*.inf' . | sed 's/^.* //' | sort -u > "$object_dir/defined.txt"
cp jprogram.inf "$object_dir/"

# inform6 -G: a Glulx story file (32 bit words; the Z-machine is far too small); the flags add -w (the unused routine and
# unreachable statement warnings of generated code), -~S (no run time checking code) and $MAX_STACK_SIZE. The story file
# is written even when there are errors, so only the exit code and the Error lines count.
output="$("$compiler" "${compiler_flags[@]}" jprogram.inf jprogram.ulx 2>&1)"
status=$?
echo "$output" | grep -E -A1 '(Error|Fatal error):' | head -200
errors="$(echo "$output" | grep -c -E '(Error|Fatal error):')"
# A class no file of the program defines (an optional dependency of a dependency or a Java library class the runtime
# does not have) or a member the program does not have was stubbed, or a call has another argument count than the
# routine (Inform 6 does not check it): the module fails, so the dependency is added or the converter is fixed
stubbed="$(echo "$generated" | grep -c -E '^Inform6 (missing class|unresolved|arity):')"
errors=$((errors + stubbed))
if [ "$status" = "0" ] && [ "$errors" = "0" ]; then
    echo "Inform 6 compiled: $artifact"
    # Run the story file: every static initializer (jclinitrun); a Glulx fatal error (exit 2) or a missing count line fails
    run="$(timeout 1800 java -Xmx1g -Xss64m "$runner" jprogram.ulx 2>&1 < /dev/null)"
    status=$?
    echo "$run" > "$object_dir/run.out"
    # Every reset line, then the other lines (at most 200; the count line is one of them)
    echo "$run" | grep -E "^Inform 6 static initializer .* left exception "
    echo "$run" | grep -v -E "^Inform 6 static initializer .* left exception " | head -200
    echo "$run" | grep -q "^Inform 6 static initializers run: " || errors=1
    if [ "$status" = "0" ] && [ "$errors" = "0" ]; then
        echo "Inform 6 ran: $artifact"
        exit 0
    fi
    echo "Inform 6 run errors: $errors (glulx exit $status)"
fi
echo "Inform 6 errors: $errors (inform6 exit $status)"
echo "Inform 6 build failed: $artifact" >&2
if [ "$fail_on_error" = "true" ]; then
    exit 1
fi
exit 0
