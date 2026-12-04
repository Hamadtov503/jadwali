#!/bin/bash
# مأخوذ من تطبيق مواعيدي. يوقف البناء إذا استُخدم عنصر يرسمه iOS بنفسه، لأنه يظهر بحروف معكوسة في العربية.
# البدائل في التطبيق:
#   نوافذ التنبيه والتأكيد (alert / confirmationDialog) -> ConfirmPopup / MessagePopup
#   اختيار التاريخ والوقت (DatePicker)                   -> Stepper بخطوات ٥ دقائق أو أيام
#   القوائم (Menu / Picker / contextMenu)                -> Chip و SimpleGrid
#   الانتقال بالدفع (NavigationLink)                     -> sheet
#   فرض اتجاه الكتابة (environment layoutDirection)      -> AppDirection فقط
#   نافذة المشاركة (UIActivityViewController) تظهر معكوسة  -> UIPrintInteractionController للطباعة
#   LazyVGrid داخل القوائم (يستقبل اللمسة في المكان المعاكس) -> SimpleGrid
set -u
cd "$(dirname "$0")/.."
patterns=(
  '\.contextMenu'
  '\.confirmationDialog'
  '\.alert\('
  '\.actionSheet'
  'DatePicker\('
  '\bPicker\('
  '\bMenu *\{'
  '\bMenu\('
  'NavigationLink'
  'UIAlertController'
  'UIMenu\b'
  'layoutDirection, \.'
  'semanticContentAttribute'
  'LazyVGrid'
  'UIActivityViewController\('
  'ShareSheet\('
)
found=0
for p in "${patterns[@]}"; do
  hits=$(grep -rnE "$p" Sources --include='*.swift' | grep -vE '^[^:]+:[0-9]+:[[:space:]]*//' | grep -v 'RTL-OK')
  if [ -n "$hits" ]; then echo "$hits"; found=1; fi
done
if [ $found -ne 0 ]; then
  echo "::error::استُخدم عنصر يرسمه iOS (يظهر معكوسًا بالعربية). استخدم بديل التطبيق — انظر scripts/check-rtl.sh."
  exit 1
fi
echo "RTL check passed."
