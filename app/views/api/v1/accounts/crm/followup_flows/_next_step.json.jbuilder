if next_step
  json.type next_step[:type]
  json.at next_step[:at]&.iso8601
  json.remaining next_step[:remaining]
  json.awaiting_reply next_step[:awaiting_reply]
  json.preview next_step[:preview]
  json.action next_step[:action]
  json.window_closed next_step[:window_closed] || false
else
  json.nil!
end
