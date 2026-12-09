#!/usr/bin/env bash
# 秘匿値とプレースホルダーを相互に置き換える。対応表は secrets/placeholders.tsv（Git の対象外）。
#
# 使い方:
#   ops/render-secrets.sh sanitize <file>...        ファイルの実値をプレースホルダーに置き換える（その場で書き換え）
#   ops/render-secrets.sh render <src_dir> <out_dir> src_dir をコピーし、out_dir 側でプレースホルダーを実値に戻す
#   ops/render-secrets.sh check [<path>...]          実値が残っていないか調べる。見つかれば 1 で終わる。
#                                                    既定は compose.override.yaml、ops/、operations/、templates-backup/、secrets.example/
#
# render の出力先は、リポジトリの外（または secrets/ の下）にすること。実値の入ったファイルをコミットしないため。
#
# 対応表の形式（タブ区切り。# で始まる行は無視）:
#   <実値> <TAB> <プレースホルダー> <TAB> <種類>
#   種類: ip   数字や . が前後に続く場合は置き換えない（192.0.2.1 が 192.0.2.10 に当たらないように）
#         hex  英数字が前後に続く場合は置き換えない（ID の先頭 8 桁など）
#         text そのまま置き換える
# 実値の長いものから順に置き換える。
set -euo pipefail

ROOT="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/.." && pwd)"
MAP="${PLACEHOLDERS_FILE:-${ROOT}/secrets/placeholders.tsv}"

die() { echo "render-secrets: $*" >&2; exit 1; }
[ -r "$MAP" ] || die "対応表が読めません: $MAP"

# perl で置き換える。$1: sanitize | render | check、残りはファイル。
run_perl() {
	local mode="$1"
	shift
	MAP="$MAP" MODE="$mode" perl -e '
		use strict; use warnings;
		open(my $fh, "<:encoding(UTF-8)", $ENV{MAP}) or die "open $ENV{MAP}: $!";
		my @rows;
		while (my $l = <$fh>) {
			chomp $l; $l =~ s/\r$//;
			next if $l =~ /^\s*(#|$)/;
			my ($real, $ph, $kind) = split /\t/, $l;
			die "bad row: $l\n" unless defined $kind && length $real && length $ph;
			push @rows, [$real, $ph, $kind];
		}
		my $mode = $ENV{MODE};
		# XML（SVG）の中では < と > をエスケープした形で置く。
		sub xml_ph { my $p = shift; $p =~ s/^</&lt;/; $p =~ s/>$/&gt;/; return $p; }
		my @subs;
		if ($mode eq "render") {
			for my $r (sort { length($b->[1]) <=> length($a->[1]) } @rows) {
				my $x = xml_ph($r->[1]);
				push @subs, [qr/\Q$r->[1]\E|\Q$x\E/, $r->[0]];
			}
		} else {
			for my $r (sort { length($b->[0]) <=> length($a->[0]) } @rows) {
				my $q = quotemeta($r->[0]);
				my $re = $r->[2] eq "ip"  ? qr/(?<![0-9.])$q(?![0-9])/
				       : $r->[2] eq "hex" ? qr/(?<![0-9A-Za-z])$q(?![0-9A-Za-z])/
				       :                    qr/$q/;
				push @subs, [$re, $r->[1], $r->[0]];
			}
		}
		my $found = 0;
		for my $f (@ARGV) {
			open(my $in, "<:encoding(UTF-8)", $f) or die "open $f: $!";
			local $/; my $s = <$in>; close $in;
			if ($mode eq "check") {
				for my $s_ (@subs) {
					my $n = () = $s =~ /$s_->[0]/g;
					if ($n) { my $p = $s_->[1]; utf8::encode($p); print "$f: $n x [$p]\n"; $found = 1; }
				}
				next;
			}
			my $orig = $s;
			my $xml = $f =~ /\.svg\z/i;
			for my $s_ (@subs) {
				my $to = ($mode eq "sanitize" && $xml) ? xml_ph($s_->[1]) : $s_->[1];
				$s =~ s/$s_->[0]/$to/g;
			}
			if ($s ne $orig) {
				open(my $out, ">:encoding(UTF-8)", $f) or die "write $f: $!";
				print $out $s; close $out;
				print "updated: $f\n";
			}
		}
		exit($found ? 1 : 0);
	' "$@"
}

cmd="${1:-}"
shift || true
case "$cmd" in
sanitize)
	[ "$#" -gt 0 ] || die "ファイルを指定してください"
	run_perl sanitize "$@"
	;;
render)
	[ "$#" -eq 2 ] || die "使い方: render <src_dir> <out_dir>"
	src="$1" out="$2"
	[ -d "$src" ] || die "ディレクトリがありません: $src"
	[ ! -e "$out" ] || die "出力先が既にあります: $out"
	case "$(readlink -f "$(dirname "$out")")/" in
	"$ROOT/secrets/"*) ;;
	"$ROOT/"*) die "出力先はリポジトリの外か secrets/ の下にしてください: $out" ;;
	esac
	cp -a "$src" "$out"
	mapfile -d '' files < <(find "$out" -type f \( -name '*.md' -o -name '*.svg' -o -name '*.tf' -o -name '*.yaml' -o -name '*.yml' -o -name '*.sh' -o -name '*.env' \) -print0)
	[ "${#files[@]}" -eq 0 ] || run_perl render "${files[@]}"
	;;
check)
	if [ "$#" -eq 0 ]; then
		set -- "$ROOT/compose.override.yaml" "$ROOT/ops" "$ROOT/operations" "$ROOT/templates-backup" "$ROOT/secrets.example"
	fi
	mapfile -d '' files < <(find "$@" -type f -print0 2>/dev/null)
	run_perl check "${files[@]}"
	;;
*)
	sed -n '2,10p' "$0" >&2
	exit 1
	;;
esac
