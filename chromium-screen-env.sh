# Sourced by Debian's /usr/bin/chromium (it reads every file in /etc/chromium.d).
#
# Hermes publishes how to reach the agent's screen in $HERMES_HOME/bot-desktop/env, and passes
# it to commands run in the foreground but not to background ones (v1.0.4), which is how an
# agent starts a browser. It then sets DISPLAY by hand and misses the D-Bus address, and
# without that Chromium shows computer use no buttons or fields, only a picture.
#
# Fills in what is missing and never replaces a value. Does nothing when the screen is not
# running, or when Chromium was pointed at another display.
_screen="${HERMES_HOME:-/opt/data}/bot-desktop"
if [ -S "$_screen/rfb.sock" ] && [ -r "$_screen/env" ]; then
  _display=$(sed -n 's/^DISPLAY=//p' "$_screen/env")
  if [ -n "$_display" ] && [ "${DISPLAY:-$_display}" = "$_display" ]; then
    export DISPLAY="$_display"
    [ -n "$XAUTHORITY" ] || export XAUTHORITY="$(sed -n 's/^XAUTHORITY=//p' "$_screen/env")"
    [ -n "$DBUS_SESSION_BUS_ADDRESS" ] || export DBUS_SESSION_BUS_ADDRESS="$(sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p' "$_screen/env")"
  fi
fi
unset _screen _display
