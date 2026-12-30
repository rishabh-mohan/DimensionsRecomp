#!/system/bin/sh
# Content verification for /data/local/tmp/lego/game (read-only).
cd /data/local/tmp/lego/game || exit 1
find disc tu23 -type f -exec stat -c 'SIZE %s %n' {} +
cd disc && find . -type f -exec sha1sum {} + | sed 's/^/SHA1 /'; cd ..
cd tu23 && find . -type f -exec sha256sum {} + | sed 's/^/SHA256 /'; cd ..
sha256sum disc/Default.xex | sed 's/^/XEX256 /'
