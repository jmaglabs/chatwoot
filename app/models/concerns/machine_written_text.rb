# Text written by a machine (an AI, often repeating what the customer wrote): it is not a template
# (Liquidable skips it), and an image in it stays a link, so that reading the message loads nothing
# from outside. The same goes for the copy of a WhatsApp template it sends (MessageTemplatePreview):
# the images in its texts stay links and the media of its title waits to be asked for.
module MachineWrittenText
  extend ActiveSupport::Concern

  # The "!" that turns a Markdown link into an image.
  MARKDOWN_IMAGE = /!+(?=\[)/

  included do
    attr_accessor :machine_written

    before_validation :keep_images_as_links, on: :create, if: :machine_written
  end

  # Also called by who reads the content before saving (the email body).
  def keep_images_as_links
    self.content = content.gsub(MARKDOWN_IMAGE, '') if content
  end
end
