#!/usr/bin/env bash
# Applies the offline-vault patch to the checked out Bitwarden tag tree.
# Fails loudly: a build that silently used unpatched upstream code would look green and be wrong.
set +e

PATCH_FILE="/tmp/offline.patch"
[ -f "$PATCH_FILE" ] || PATCH_FILE=".github/offline.patch"
if [ ! -f "$PATCH_FILE" ]; then
  echo "PATCH-MISSING"
  exit 1
fi
echo "PATCH-FILE=$PATCH_FILE SIZE=$(wc -c < "$PATCH_FILE")"

if git apply --check "$PATCH_FILE" 2>/tmp/apply-check.log; then
  git apply "$PATCH_FILE"
  APPLY_MODE="git-apply"
else
  echo "GIT-APPLY-CHECK-FAILED"
  sed -n '1,20p' /tmp/apply-check.log
  if git apply --3way "$PATCH_FILE" 2>/tmp/apply-3way.log; then
    APPLY_MODE="git-apply-3way"
  else
    echo "GIT-APPLY-3WAY-FAILED"
    sed -n '1,20p' /tmp/apply-3way.log
    exit 1
  fi
fi
echo "APPLY-MODE=$APPLY_MODE"

OFFLINE_DIR="app/src/main/kotlin/com/x8bit/bitwarden/data/vault/offline"
COUNT=$(find "$OFFLINE_DIR" -name '*.kt' 2>/dev/null | wc -l | tr -d ' ')
echo "OFFLINE-FILES=$COUNT"
[ "$COUNT" = "10" ] || { echo "OFFLINE-FILE-COUNT-BAD expected=10"; exit 1; }

check() {
  grep -q "$2" "$1" || { echo "CHECK-FAILED $3"; exit 1; }
  echo "CHECK-OK $3"
}

check "$OFFLINE_DIR/OutboxReplayer.kt" "reconcileUnknown" "unknown-reconcile"
check "$OFFLINE_DIR/OutboxReplayer.kt" "flattenLeaves" "full-field-compare"
check "$OFFLINE_DIR/util/OfflineErrors.kt" "isConnectPhaseTimeout" "connect-vs-read-timeout"
check "$OFFLINE_DIR/dao/OutboxDao.kt" "getReplayable" "replay-whitelist"
check "$OFFLINE_DIR/dao/OutboxDao.kt" "getUnknown" "unknown-query"
check "$OFFLINE_DIR/dao/OutboxDao.kt" "markReplayable" "unknown-replay-exit"
check "$OFFLINE_DIR/dao/OutboxDao.kt" "convertToCreate" "update-404-to-create"
check "$OFFLINE_DIR/dao/OutboxDao.kt" "saveCipherAndEnqueue" "txn-save-enqueue"
check "$OFFLINE_DIR/OutboxCipherWriter.kt" "saveCipherAndEnqueue" "writer-uses-txn"
check "app/src/main/kotlin/com/x8bit/bitwarden/data/vault/datasource/disk/database/VaultDatabase.kt" "version = 11" "db-version-11"
check "app/src/main/kotlin/com/x8bit/bitwarden/data/vault/datasource/disk/VaultDiskSourceImpl.kt" "mergeVaultData" "sync-gate"
check "app/src/main/kotlin/com/x8bit/bitwarden/data/vault/manager/CipherManagerImpl.kt" "saveOfflineCreate" "offline-create-branch"

echo "PATCH-OK"
exit 0
