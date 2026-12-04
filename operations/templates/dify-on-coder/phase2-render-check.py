"""Builds a small Terraform configuration that renders coder_script.dify of the dify template.

Usage: python3 -I phase2-render-check.py <path/to/main.tf> <out/test.tf>

Terraform's indented heredoc (<<-) strips the smallest indentation of all source lines,
interpolation lines included, so the script must be rendered by Terraform itself to check
it with "bash -n". The output config needs the module files in ./sso next to it.
"""

import re
import sys

src, out = sys.argv[1], sys.argv[2]
t = open(src).read()
loc = re.search(r"(  sso_files = .*?\n  sso_write = .*?\n)", t).group(1)
scr = re.search(r'resource "coder_script" "dify" \{.*?script\s+=\s+(<<-EOT\n.*?\n\s*EOT\n)', t, re.S).group(1)
open(out, "w").write(
    'variable "dify_version" { default = "1.20.0" }\n'
    'variable "sso_enabled" { default = true }\n'
    'variable "vector_store" { default = "elasticsearch-ja" }\n'
    "locals {\n"
    "  dify_port   = 8080\n"
    '  dind_socket = "unix:///run/dind/docker.sock"\n' + loc + "  script = " + scr + "}\n"
)
