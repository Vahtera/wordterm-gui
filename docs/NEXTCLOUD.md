# Nextcloud (WebDAV)

*File → Open from Nextcloud…* talks to your server directly over WebDAV. It works on every platform and reads
and writes the real files, so Nextcloud's own sync keeps working as usual.

1. In Nextcloud: *Settings → Security → Devices & sessions → Create new app password*. Use this instead of your
   normal password; it can be revoked there at any time (and works with two-factor authentication).
2. In the app: enter the server (`cloud.example.com`; a pasted WebDAV address also works), your user name and the
   app password. The login is checked, the password is stored in the system keychain, and you can browse to the
   project folder.
3. Recent projects reopen with the stored password.

Notes
* The user name must be the Nextcloud *user id*; the address used is `…/remote.php/dav/files/<user>/`.
* Opening downloads the whole project once; saving only uploads changed files (ETags).
* Transient server errors (502/503/504, Cloudflare 520–524, dropped connections) are retried automatically on a
  fresh connection. If you see one anyway, the message says what the server answered.
* A server behind a proxy (Cloudflare, ...) must pass `PROPFIND`, `MKCOL` and `PUT` through.
* Not implemented yet: creating a *new* project directly on Nextcloud, and signing in through the browser
  (Login Flow v2) instead of an app password.
