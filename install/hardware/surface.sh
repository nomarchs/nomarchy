# The Marvell Wi-Fi firmware is for x86 Surfaces only; Snapdragon Surfaces use Qualcomm Wi-Fi.
if nomarchy-hw-surface && nomarchy-hw-x86; then
  nomarchy-pkg-add linux-firmware-marvell
fi
