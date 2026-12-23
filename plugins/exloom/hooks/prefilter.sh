# exloom — cheap checks on the raw hook payload, run before lib.sh is loaded.
# Each answers "could this payload concern the hook at all?" and may say yes too
# often, never too rarely: a false yes costs a full check, a false no is a bypass.

exloom_may_touch_receipts() {
  case "$1" in
    *verdicts*|*exloom-tests*|*reviews*|*exloom-gate*|*clean*|*apply*|*record-verdict*|*person*|*record-tests*|*git*|*refs*|*workflows*|*wf_*|*agent-*) return 0 ;;
  esac
  return 1
}

exloom_may_publish() {   # quotes and backslashes out first: the shell drops them from `pu""sh`
  local p="${1//\\\\\\n/}"; p="${p//\\/}"; p="${p//\"/}"; p="${p//\'/}"
  case "$p" in
    *[Pp][Uu][Ss][Hh]*|*send-pack*|*create*|*new*|*merge_pull_request*|*delete_file*) return 0 ;;
  esac
  return 1
}

exloom_may_be_reviewer() {
  case "$1" in
    *l1-reviewer*|*adversarial-reviewer*|*security-auditor*) return 0 ;;
  esac
  return 1
}
