# Adds the app's translations to the names of the desktop entry's actions.
# Usage: awk -f translate_desktop_entry.awk lib/l10n/arb/app_*.arb <entry>

BEGIN {
  key["shuffle"] = "nowPlayingShuffleLibrary"
  key["loved"] = "appActionLoved"
  key["recognize"] = "appActionRecognize"
  key["search"] = "mornyeSearch"
  for (action in key) wanted[key[action]] = 1
}

FNR == 1 && FILENAME ~ /\.arb$/ {
  locale = FILENAME
  sub(/^.*app_/, "", locale)
  sub(/\.arb$/, "", locale)
  # A lone regional file serves the whole language. Chinese has two.
  if (locale !~ /^zh/) sub(/_.*$/, "", locale)
  if (!(locale in seen)) locales[++count] = locale
  seen[locale] = 1
}

FILENAME ~ /\.arb$/ {
  if (match($0, /^  "[A-Za-z0-9]+": "/)) {
    name = substr($0, 4, RLENGTH - 7)
    text = substr($0, RLENGTH + 1)
    sub(/",?[ \r]*$/, "", text)
    # The names hold no JSON escapes; one that does stays English.
    if ((name in wanted) && text !~ /\\/) title[locale, name] = text
  }
  next
}

/^\[/ {
  action = ""
  if ($0 ~ /^\[Desktop Action /) {
    action = substr($0, 17)
    sub(/\].*$/, "", action)
  }
}

{ print }

/^Name=/ && (action in key) {
  english = substr($0, 6)
  for (i = 1; i <= count; i++) {
    text = title[locales[i], key[action]]
    if (text != "" && text != english) {
      print "Name[" locales[i] "]=" text
    }
  }
}
