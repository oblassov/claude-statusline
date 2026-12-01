# The project's commands. Every script is POSIX sh; the tests need only sh and jq (README "Tests").
.PHONY: test lint format

# Every tests/*.test.sh file; about 3 s.
test:
	sh tests/run.sh

# shfmt is given the shell files' paths, not ".", because inside the sandbox protected paths under .claude/ are
# masked by unreadable stubs and "shfmt -d ." fails on them. A new shell file outside statusline and tests/ must be
# added here.
lint:
	shellcheck -x -- statusline tests/*.sh
	shfmt -d statusline tests

# shfmt reads its options from .editorconfig.
format:
	shfmt -w statusline tests
