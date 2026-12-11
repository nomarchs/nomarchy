# A language the install media preset (/etc/nomarchy/language) becomes this
# user's desktop language; the system step generated its locale.
code=
[[ -r /etc/nomarchy/language ]] && read -r code </etc/nomarchy/language
if [[ -n $code ]]; then
  "$NOMARCHY_PATH/bin/nomarchy-language" seed "$code" || echo "Could not set the preset language $code" >&2
fi
