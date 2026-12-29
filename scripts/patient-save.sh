# shellcheck shell=sh
# Saves over a file that another program is reading: on Windows such a save is refused, so it is tried again (ID-1331).
# scripts/patient_save.py says why. Source this file, then: patiently cp "$new" "$file"

# Runs the command given until it works, for about 5 seconds. Its own message and answer come from the last try.
patiently() {
  patient_tries=0
  until "$@" 2> /dev/null; do
    patient_tries=$((patient_tries + 1))
    if [ "$patient_tries" -ge 100 ]; then
      "$@"
      return
    fi
    sleep 0.05
  done
}
