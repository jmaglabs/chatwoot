require 'rails_helper'

RSpec.describe WebhookAudits::Curl do
  describe '.build' do
    it 'repeats the request without filtered or transport headers and quotes the shell' do
      curl = described_class.build(method: 'POST', url: 'https://chat.example.com/bot',
                                   headers: { 'Host' => 'chat.example.com', 'X-Hub-Signature' => '[FILTRADO]', 'Content-Type' => 'application/json' },
                                   body: { 'text' => %({"text":"it's"}), 'truncated' => false })

      expect(curl).to eq(<<~CURL.chomp)
        curl -X POST 'https://chat.example.com/bot' \\
          -H 'Content-Type: application/json' \\
          --data-raw '{"text":"it'\\''s"}'
      CURL
    end
  end
end
