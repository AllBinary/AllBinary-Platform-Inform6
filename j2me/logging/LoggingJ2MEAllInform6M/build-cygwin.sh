#!/usr/bin/env bash

# Compiles the Inform 6 files the Inform 6 converter generated with inform6 -G (Glulx). The Inform 6 files are the Goose
# converter's output translated to Inform 6, so a project is one program like Goose: the hand written runtime, the Inform 6
# sources of the dependencies (META-INF/inform6/src of their jars) and this project are copied to one tree and
# Inform6ProgramGenerator writes jprogram.inf (class ids, the runtime, every file, String literal arrays, method
# dispatchers, field accessors, Main, and stubs for classes of dependencies Maven does not add, which are reported).
# inform6 compiles it to a story file that is not run.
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
generated="$(java "$generator" . jprogram.inf)" || { echo "$generated"; exit 1; }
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
    exit 0
fi
echo "Inform 6 errors: $errors (inform6 exit $status)"
echo "Inform 6 build failed: $artifact" >&2
if [ "$fail_on_error" = "true" ]; then
    exit 1
fi
exit 0
