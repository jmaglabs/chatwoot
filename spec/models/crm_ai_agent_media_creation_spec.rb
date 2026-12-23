require 'rails_helper'

# Imagens e vídeos of an agent (CrmAiAgentMediaCreation).
RSpec.describe CrmAiAgent do
  let(:agent) { create(:crm_ai_agent) }

  it 'creates nothing by default and checks the choices of Imagens e vídeos' do
    expect(agent).to have_attributes(media_creation: 'off', image_model: nil, video_model: nil, creates_media?: false)

    agent.update!(media_creation: ' Images ', image_model: ' acme/pintor ', video_model: '')
    expect(agent.reload).to have_attributes(media_creation: 'images', image_model: 'acme/pintor', video_model: nil, creates_media?: true)

    expect(agent.dup.tap { |copy| copy.media_creation = 'music' }).not_to be_valid
    expect(agent.dup.tap { |copy| copy.image_model = nil }).not_to be_valid
    expect(agent.dup.tap { |copy| copy.media_creation = 'images_and_videos' }).not_to be_valid
    expect(agent.dup.tap { |copy| copy.image_model = '../x y' }).not_to be_valid
  end

  it 'keeps the choices in a version, as the rest of the configuration' do
    agent.update!(media_creation: 'images_and_videos', image_model: 'acme/pintor', video_model: 'acme/filme')
    config = Crm::AiAgents::Config.of(agent)

    expect(config).to include('media_creation' => 'images_and_videos', 'image_model' => 'acme/pintor', 'video_model' => 'acme/filme')
    expect(Crm::AiAgents::Config.changed_fields({}, config)).to include('media_creation', 'image_model', 'video_model')
    # A version from before Imagens e vídeos creates nothing.
    expect(Crm::AiAgents::Config.changed_fields({}, { 'media_creation' => 'off', 'image_model' => nil, 'video_model' => nil })).to be_empty
  end
end
