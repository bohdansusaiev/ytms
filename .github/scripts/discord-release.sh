#!/usr/bin/env bash
# Posts a published release to Discord: its notes, and a download for each kind of Mac.
#   .github/scripts/discord-release.sh v0.0.24            posts to $DISCORD_WEBHOOK
#   .github/scripts/discord-release.sh v0.0.24 --dry-run  prints the message instead
set -euo pipefail

tag="$1"
message="$(gh release view "$tag" --repo kasvith/ytms --json tagName,url,publishedAt,assets,body | jq '
  # git-cliff writes the notes for GitHub: here the heading is the title, the groups get an emoji, and "*(scope)*" is bold.
  def notes:
    .body | gsub("\r"; "") | gsub("<!--[^>]*-->"; "")
    | split("\n") | map(select(startswith("## ") | not)) | join("\n")
    | gsub("### Features\n+"; "### ✨ New\n") | gsub("### Bug Fixes\n+"; "### 🐛 Fixed\n")
    | gsub("### Performance\n+"; "### ⚡ Faster\n") | gsub("### Security\n+"; "### 🔒 Security\n")
    | gsub("- \\*\\((?<scope>[^)]+)\\)\\* "; "- **\(.scope):** ")
    | gsub("\n\n+"; "\n") | sub("^\\s+"; "") | sub("\\s+$"; "");
  # Discord takes 4096 characters: longer notes end at a whole line.
  def cut($most): if length <= $most then . else (.[:$most] | sub("\n[^\n]*$"; "")) + "\n- …and more in the release notes" end;
  def download($name; $suffix): .assets[].url | select(endswith($suffix)) | "[\($name)](\(.))";

  {
    username: "ytms",
    avatar_url: "https://ytms.kasvith.me/icon.png",
    allowed_mentions: { parse: [] },
    embeds: [{
      title: "ytms \(.tagName | ltrimstr("v")) is out 🎉",
      url,
      color: 15609663,
      thumbnail: { url: "https://ytms.kasvith.me/icon.png" },
      description: (notes | cut(3800)),
      fields: [
        { name: "Download", value: ([download("Apple silicon"; "-apple-silicon.dmg"), download("Intel"; "-intel.dmg"), "[Release notes](\(.url))"] | join(" · ")) },
        { name: "Or install from Terminal", value: "```sh\ncurl -fsSL https://ytms.kasvith.me/install.sh | sh\n```" },
        { name: "Already have ytms?", value: "It offers the update by itself." }
      ],
      footer: { text: "ytms.kasvith.me" },
      timestamp: .publishedAt
    }]
  }')"

if [ "${2:-}" = "--dry-run" ]; then
  echo "$message"
elif [ -z "${DISCORD_WEBHOOK:-}" ]; then
  echo "RELEASE_DISCORD_WEBHOOK secret not set; skipping"
else
  # wait=true: Discord answers once the message is really posted, or says what is wrong with it.
  reply="$(curl -sS --fail-with-body --retry 3 -H 'Content-Type: application/json' --data-binary "$message" \
    "$DISCORD_WEBHOOK?wait=true")" || { echo "$reply"; exit 1; }
  echo "Posted $tag to Discord"
fi
