# An audio, a photo, a PDF or a video that the AI cannot read. pdf_scan: it has only pictures, and the model sees none.
class Crm::Ai::MediaError < StandardError
  CODES = %w[audio_not_accepted audio_too_big audio_too_long audio_format audio_unreadable
             photo_not_accepted photo_too_big photo_format photo_unreadable
             pdf_not_accepted pdf_too_big pdf_too_long pdf_password pdf_scan pdf_unreadable
             video_not_accepted video_too_big video_too_long video_format video_unreadable].freeze

  attr_reader :code

  def initialize(code)
    @code = code.to_s
    super(@code)
  end

  def kind
    code.split('_').first
  end
end
