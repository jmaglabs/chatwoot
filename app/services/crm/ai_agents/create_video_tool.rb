# The video creation as the model sees it (Crm::AiAgents::MediaCreation decides what runs).
class Crm::AiAgents::CreateVideoTool < RubyLLM::Tool
  description 'Ask for a short video made by AI, sent to the customer in some minutes, after your answer. Use it only when the ' \
              'customer asks for a video. It is expensive: at most one per conversation. Never put personal data in the description.'
  parameter :description, description: 'What the video must show, in plain words (no names, phones, e-mails or documents)'
  parameter :shape, description: 'landscape, portrait or square (landscape when unsure)', required: false

  def self.tool_name
    'create_video'
  end

  def initialize(session:)
    super()
    @session = session
  end

  def name
    self.class.tool_name
  end

  def execute(description: nil, shape: nil)
    @session.create_video(description, shape)
  end
end
