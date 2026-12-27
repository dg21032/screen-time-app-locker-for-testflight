# Runs a command and prints its output with the Apple account's name, team ID and any
# email address hidden, because this repository's logs can be public.
# Output appears when the command ends, since the name is only known once it has been printed.
require "open3"

def redact(text)
  text = text.dup.force_encoding("UTF-8").scrub("?")
  plain = text.gsub(/\e\[[0-9;]*m/, "")
  people = plain.scan(/(?:Apple|iPhone|Mac|iOS) (?:Distribution|Development|Developer)[^:\n]*: (.+?) \(([A-Z0-9]{10})\)/)
  names = people.map(&:first) + plain.scan(/^.*\| *(?:Organi[sz]ation|Common Name|Team Name) *\| *(.+?) *\|/).flatten
  teams = people.map(&:last) + plain.scan(/(?:team[_ -]?id|TEAM|Organi[sz]ation(?:al)? Unit|User ID)[^A-Za-z0-9\n][^A-Z0-9\n]*([A-Z0-9]{10})\b/i).flatten
  (names + teams).map(&:strip).reject { |s| s.length < 4 }.uniq.sort_by { |s| -s.length }.each { |s| text.gsub!(s, "[hidden]") }
  text.gsub(/[\w.+-]+@[\w-]+\.[\w.-]+/, "[hidden]")
end

if $PROGRAM_NAME == __FILE__
  output, status = Open3.capture2e(*ARGV)
  puts redact(output)
  exit(status.exitstatus || 1)
end
