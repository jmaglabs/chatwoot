# The reaction of the team to a message of the customer on Telegram, used by MessageReactions::SendService.
# https://core.telegram.org/bots/api#setmessagereaction
class Telegram::SendReactionService
  TIMEOUT = 8
  NETWORK_ERRORS = [Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, HTTParty::Error].freeze
  # The only ones Telegram takes from a bot: https://core.telegram.org/bots/api#reactiontypeemoji
  EMOJIS = %w[
    ❤ 👍 👎 🔥 🥰 👏 😁 🤔 🤯 😱 🤬 😢 🎉 🤩 🤮 💩 🙏 👌 🕊 🤡 🥱 🥴 😍 🐳 ❤‍🔥 🌚 🌭 💯 🤣 ⚡ 🍌 🏆 💔
    🤨 😐 🍓 🍾 💋 🖕 😈 😴 😭 🤓 👻 👨‍💻 👀 🎃 🙈 😇 😨 🤝 ✍ 🤗 🫡 🎅 🎄 ☃ 💅 🤪 🗿 🆒 💘 🙉 🦄 😘 💊
    🙊 😎 👾 🤷‍♂ 🤷 🤷‍♀ 😡
  ].freeze

  pattr_initialize [:channel!]

  # emoji nil removes the reaction. Telegram gives it no id and says nothing more about it later.
  def perform(chat_id, message_id, emoji)
    reaction = emoji ? [{ type: 'emoji', emoji: MessageReactions::Emoji.plain(emoji) }] : []
    response = HTTParty.post("#{channel.telegram_api_url}/setMessageReaction",
                             headers: { 'Content-Type' => 'application/json' }, timeout: TIMEOUT,
                             body: { chat_id: chat_id, message_id: message_id, reaction: reaction }.to_json)
    return if response.success?

    Rails.logger.warn("[Telegram] reaction refused: HTTP #{response.code}")
    raise MessageReactions::Refused, I18n.t('message_reactions.errors.refused', channel: 'Telegram')
  rescue *NETWORK_ERRORS => e
    Rails.logger.warn("[Telegram] reaction not sent: #{e.class}")
    raise MessageReactions::Refused, I18n.t('message_reactions.errors.no_answer', channel: 'Telegram')
  end
end
