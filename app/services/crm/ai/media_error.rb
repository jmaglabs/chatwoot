# An audio or a photo that the AI cannot read. code: audio_not_accepted, audio_too_big, audio_too_long,
# audio_format, audio_unreadable, photo_not_accepted, photo_too_big, photo_format or photo_unreadable.
class Crm::Ai::MediaError < StandardError
  CODES = %w[audio_not_accepted audio_too_big audio_too_long audio_format audio_unreadable
             photo_not_accepted photo_too_big photo_format photo_unreadable].freeze

  attr_reader :code

  def initialize(code)
    @code = code.to_s
    super(@code)
  end

  def kind
    code.split('_').first
  end
end
