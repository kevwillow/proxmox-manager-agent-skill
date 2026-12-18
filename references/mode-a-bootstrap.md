# Mode A bootstrap: the one-time setup

One-time setup for Mode A in `SKILL.md`: the `<agent>@pve` user, its API token and the root SSH key.
Follow it step by step as written. Nothing here is a shortcut: each check exists because the
root@pam password is sent to a host over the network.

Bootstrap this mode as follows:

1. Save the root@pam password in a mode-600 file, for example
   `~/.config/pve/<host>.password`; never put it on a command line.
2. Pin the host certificate, and have the user confirm the pin before any
   password is sent. The pin read over the network proves nothing by itself:
   whoever answers on port 8006 during setup could hand over their own key and
   collect the root password. Read the pin and save it:

   ```bash
   # No certificate must mean no pin: hashing empty input exits 0 with a valid-looking pin.
   mkdir -p -m 700 ~/.config/pve &&
   KEY=$(echo | openssl s_client -connect $H:8006 2>/dev/null | openssl x509 -pubkey -noout) && [ -n "$KEY" ] &&
   DER=$(set -o pipefail; echo "$KEY" | openssl pkey -pubin -outform der | base64) && [ -n "$DER" ] &&
   PIN=$(echo "$DER" | base64 -d | openssl dgst -sha256 -binary | base64) && [ -n "$PIN" ] &&
   install -m 600 /dev/null ~/.config/pve/<host>.pin &&
   printf 'sha256//%s' "$PIN" > ~/.config/pve/<host>.pin && echo "pin read over the network: $PIN"
   ```

   Ask the user to run this on the host's own console (or an SSH session whose
   host key they have already checked), and to read the result back:

   ```bash
   echo | openssl s_client -connect localhost:8006 2>/dev/null | openssl x509 -pubkey -noout | openssl pkey -pubin -outform der | openssl dgst -sha256 -binary | base64
   ```

   Only with the value the user read on the console, request a ticket. It goes
   nowhere unless the saved pin matches it. `-k` is needed for the self-signed
   certificate, while `--pinnedpubkey` still enforces the pin.

   ```bash
   HOSTPIN='<the value the user read on the host console>'
   PIN=$(sed 's#^sha256//##' ~/.config/pve/<host>.pin) && [ -n "$PIN" ] &&
   if [ "$PIN" != "$HOSTPIN" ]; then echo "The pins differ: stop, send no password, tell the user." >&2; false; fi &&
   umask 077 &&   # the ticket is a root credential: keep it off the screen
   curl -sS --fail-with-body -k --pinnedpubkey "sha256//$PIN" https://$H:8006/api2/json/access/ticket \
     --data-urlencode 'username=root@pam' --data-urlencode "password@$PWFILE" > ticket.json
   ```

3. With cookie `PVEAuthCookie=<ticket>` and header
   `CSRFPreventionToken: <csrf>`, create the user and grant it access. Stop at
   the first refusal: "already exists" means it is someone else's user.

   ```text
   POST /access/users            userid=<agent>@pve
   PUT  /access/acl              path=/ users=<agent>@pve roles=Administrator propagate=1
   POST /access/users/<agent>@pve/token/agent   privsep=0
   ```

   The final response's `.data.value` is the token secret and is shown only
   once. Write the whole header value straight to a mode-600 file without
   printing it (the pin was saved in step 2):

   ```bash
   # The secret is shown once: delete the response only after it is saved.
   T=~/.config/pve/<host>.token
   mkdir -p -m 700 ~/.config/pve &&
   install -m 600 /dev/null "$T.new" &&
     jq -ej '.data | select((.value // "") != "" and (.["full-tokenid"] // "") != "") | "PVEAPIToken=\(.["full-tokenid"])=\(.value)"' token-response.json > "$T.new" &&
     [ -s "$T.new" ] && mv "$T.new" "$T" && rm token-response.json
   ```
4. Install the root SSH key without `sshpass`, using OpenSSH askpass. On PVE,
   `/root/.ssh/authorized_keys` is a symlink to
   `/etc/pve/priv/authorized_keys`. The password must not go to an unchecked
   host: first fetch the host key, and add it to `known_hosts` only after the
   user has compared its fingerprint with
   `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` on the host's console.
   With askpass forced, an unknown key would otherwise be "answered" with the
   password, so the login insists on a known key.

   ```bash
   ssh-keyscan -t ed25519 $H > hostkey && ssh-keygen -lf hostkey   # the user compares this
   ```

   Only once the user says the fingerprints match:

   ```bash
   cat hostkey >> ~/.ssh/known_hosts && rm hostkey &&
   SSH_ASKPASS=<script-that-cats-the-password-file> SSH_ASKPASS_REQUIRE=force DISPLAY=x \
     setsid -w ssh -o PubkeyAuthentication=no -o StrictHostKeyChecking=yes root@$H \
     'cat >> /root/.ssh/authorized_keys' < ~/.ssh/<key>.pub
   ```

5. Delete the password file and `ticket.json`.
