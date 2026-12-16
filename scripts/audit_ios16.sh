#!/bin/sh
# 扫描 iOS 17+ 专属 API，确保重写版维持 iOS 16.0 兼容。
set -u
cd "$(dirname "$0")/.." || exit 1
PATTERNS='@Observable|ContentUnavailableView|SwiftData|import Observation|import TipKit|symbolEffect|sensoryFeedback|containerRelativeFrame|defaultScrollAnchor|topBarTrailing|topBarLeading|\.primaryAction|CKSyncEngine|AVExperienceController|ScrollPosition'
echo "== iOS 17+ API 扫描 =="
HITS=$(grep -rnE "$PATTERNS" Sources Tests | grep -vE ':[0-9]+:[[:space:]]*(//|/\*|\*)' || true)
if [ -n "$HITS" ]; then
  echo "$HITS"
  echo "!! 发现 iOS 17+ 关键字，请替换为 iOS 16 兼容实现"
  exit 2
else
  echo "OK: 未发现 iOS 17+ 专属 API"
fi
echo "== 最新部署目标 =="
grep -n "IPHONEOS_DEPLOYMENT_TARGET\|deploymentTarget\|MinimumOSVersion" project.yml Resources/Info.plist 2>/dev/null | head -20
echo "== Swift 文件数 =="
find Sources Tests -name '*.swift' | wc -l
