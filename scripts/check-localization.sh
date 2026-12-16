#!/bin/bash
# Fails if a Russian string literal in Sources has no English translation in
# Resources/en.lproj/Localizable.strings, or if that file has a key no code uses.
# A literal with Swift interpolation matches a key with format specifiers in
# their place: "Слой \(n)" matches "Слой %lld".
set -euo pipefail
cd "$(dirname "$0")/.."

STRINGS=Resources/en.lproj/Localizable.strings
plutil -lint "$STRINGS" Resources/en.lproj/InfoPlist.strings >/dev/null

plutil -convert json -o - "$STRINGS" | perl -CSD -MJSON::PP -e '
    my %keys = map { $_ => 0 } keys %{ JSON::PP->new->utf8(0)->decode(do { local $/; <STDIN> }) };
    my ($missing, $stale) = (0, 0);
    for my $file (glob("Sources/*/*.swift")) {
        open my $fh, "<:encoding(UTF-8)", $file or die "$file: $!";
        while (my $line = <$fh>) {
            while ($line =~ /"((?:[^"\\]|\\.)*)"/g) {
                my $literal = $1;
                next unless $literal =~ /\p{Cyrillic}/;
                my $pattern = join "%(?:\@|lld|ld|d|lf|f)",
                    map { quotemeta } split /\\\((?:[^()]|\([^()]*\))*\)/, $literal, -1;
                my @hits = grep { /\A$pattern\z/ } keys %keys;
                if (@hits) { $keys{$_}++ for @hits }
                else { print "missing translation: $file:$.: \"$literal\"\n"; $missing++ }
            }
        }
    }
    for (sort grep { !$keys{$_} } keys %keys) { print "unused key: \"$_\"\n"; $stale++ }
    printf "%d keys, %d missing, %d unused\n", scalar(keys %keys), $missing, $stale;
    exit($missing || $stale ? 1 : 0);
'
