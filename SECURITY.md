# Security

pchealth never changes anything unless you run -Fix and say yes. Plain runs and -Json only read things. They don't send data anywhere, and the installer verifies a SHA256 hash before copying anything into `%LOCALAPPDATA%\PCHealth`. It does ask for admin (UAC) so a couple of checks can read drive data that needs it, and it runs fine without it.

If you find a real hole in that, for example a way to trick the installer into writing outside its own folder, please don't post the details in a public issue. Try GitHub's private reporting instead: the Security tab on this repo should have a "Report a vulnerability" option. If you don't see one, open an issue that just says you'd like to report something privately, with no exploit details in it, and I'll work out a way to get in touch.

I'll fix it and credit you in the changelog unless you'd rather I didn't.
