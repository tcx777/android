#!/usr/bin/env bash
# Applies the offline-vault patch to the checked out Bitwarden tag tree.
# Fails loudly: a build that silently used unpatched upstream code looks green and is wrong.
set +e

CANON="app/src/main/kotlin/com/x8bit/bitwarden/data/vault/offline"
PATCH_FILE="/tmp/offline.patch"
[ -f "$PATCH_FILE" ] || PATCH_FILE=".github/offline.patch"
[ -f "$PATCH_FILE" ] || { echo "PATCH-MISSING"; exit 1; }

echo "PATCH-FILE=$PATCH_FILE SIZE=$(wc -c < "$PATCH_FILE")"
echo "HEAD-BEFORE=$(git rev-parse --short HEAD)"
echo "STATUS-BEFORE:"
git status --porcelain | head -n 25
echo "STATUS-BEFORE-END"

# Stale copies of the offline layer from earlier experiments would be compiled instead of the
# patched files and would shadow them on case-insensitive lookups. Remove anything outside the
# canonical path before applying.
for f in OutboxEntity.kt OutboxDao.kt OfflineCipherPayload.kt OutboxCipher.kt OfflineErrors.kt \
         OutboxCipherWriter.kt OutboxFlushResult.kt OutboxReplayer.kt OutboxSyncWorker.kt \
         OfflineSyncScheduler.kt; do
  find app/src/main/kotlin -name "$f" -not -path "$CANON/*" -print -delete 2>/dev/null
done
echo "DUPLICATES-CLEARED"

if git apply --check "$PATCH_FILE" 2>/tmp/apply-check.log; then
  git apply "$PATCH_FILE"
  APPLY_MODE="git-apply"
else
  echo "GIT-APPLY-CHECK-FAILED"
  sed -n '1,25p' /tmp/apply-check.log
  if git apply --3way "$PATCH_FILE" 2>/tmp/apply-3way.log; then
    APPLY_MODE="git-apply-3way"
  else
    echo "GIT-APPLY-3WAY-FAILED"
    sed -n '1,25p' /tmp/apply-3way.log
    exit 1
  fi
fi
echo "APPLY-MODE=$APPLY_MODE"
echo "HEAD-AFTER=$(git rev-parse --short HEAD)"

COUNT=$(find "$CANON" -name '*.kt' 2>/dev/null | wc -l | tr -d ' ')
echo "OFFLINE-FILES=$COUNT"
[ "$COUNT" = "10" ] || { echo "OFFLINE-FILE-COUNT-BAD expected=10"; exit 1; }

# Show exactly what the compiler will read, and refuse to continue on a stale copy.
echo "FIND-CANON-COPIES:"
find app -name 'OutboxCipherWriter.kt' -print
echo "FIND-CANON-COPIES-END"
echo "WRITER-95-110:"
sed -n '95,112p' "$CANON/OutboxCipherWriter.kt"
echo "WRITER-95-110-END"
BASE_N=$(grep -c 'existing?\.revisionDate' "$CANON/OutboxCipherWriter.kt")
STALE_N=$(grep -c 'revisionDateOf' "$CANON/OutboxCipherWriter.kt" || true)
echo "WRITER-BASE-PATTERN=$BASE_N WRITER-STALE-PATTERN=$STALE_N"
if [ "$BASE_N" = "0" ] || [ "$STALE_N" != "0" ]; then
  echo "WRITER-STALE-COPY-DETECTED"
  exit 1
fi

check() {
  grep -q "$2" "$1" || { echo "CHECK-FAILED $3"; exit 1; }
  echo "CHECK-OK $3"
}

check "$CANON/OutboxReplayer.kt" "reconcileUnknown" "unknown-reconcile"
check "$CANON/OutboxReplayer.kt" "flattenLeaves" "full-field-compare"
check "$CANON/util/OfflineErrors.kt" "isConnectPhaseTimeout" "connect-vs-read-timeout"
check "$CANON/util/OfflineErrors.kt" "connection closed" "ssl-close-message-guard"
check "$CANON/util/OfflineErrors.kt" "SSLException" "ssl-parent-class-guard"
check "$CANON/dao/OutboxDao.kt" "getOperationForEntity" "same-item-merge"
check "$CANON/dao/OutboxDao.kt" "cancelPendingCreate" "create-then-delete-cancel"
check "$CANON/OutboxCipherWriter.kt" "replaceCipherAndRequeue" "writer-merge-call"
check "$CANON/dao/OutboxDao.kt" "getReplayable" "replay-whitelist"
check "$CANON/dao/OutboxDao.kt" "getUnknown" "unknown-query"
check "$CANON/dao/OutboxDao.kt" "markReplayable" "unknown-replay-exit"
check "$CANON/dao/OutboxDao.kt" "convertToCreate" "update-404-to-create"
check "$CANON/dao/OutboxDao.kt" "saveCipherAndEnqueue" "txn-save-enqueue"
check "$CANON/OutboxCipherWriter.kt" "saveCipherAndEnqueue" "writer-uses-txn"
check "app/src/main/kotlin/com/x8bit/bitwarden/data/vault/datasource/disk/database/VaultDatabase.kt" "version = 11" "db-version-11"
check "app/src/main/kotlin/com/x8bit/bitwarden/data/vault/datasource/disk/VaultDiskSourceImpl.kt" "mergeVaultData" "sync-gate"
check "app/src/main/kotlin/com/x8bit/bitwarden/data/vault/manager/CipherManagerImpl.kt" "saveOfflineCreate" "offline-create-branch"
check "app/src/main/kotlin/com/x8bit/bitwarden/data/vault/manager/CipherManagerImpl.kt" "savedOffline = true" "offline-ui-marker"
check "app/src/main/kotlin/com/x8bit/bitwarden/ui/vault/feature/addedit/VaultAddEditViewModel.kt" "已离线保存" "offline-snackbar"

echo "PATCH-OK"
exit 0
