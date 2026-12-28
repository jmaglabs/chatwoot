require 'rails_helper'

RSpec.describe InstagramCommentAutomation do
  let(:channel) { create(:channel_instagram, auth_type: 'unified_login', expires_at: nil) }
  let(:inbox) { channel.inbox }
  let(:instagram_post) { create(:instagram_post, inbox: inbox) }

  def automation(**)
    create(:instagram_comment_automation, inbox: inbox, **)
  end

  def comment(text = 'Quero', **)
    create(:instagram_comment, instagram_post: instagram_post, text: text, **)
  end

  describe '.for' do
    it 'finds the keyword as a word, whatever the case and the accents' do
      rule = automation(match_type: 'contains', keywords: ['Preço', '🔥'])

      expect(['qual o PRECO?', 'preço por favor', 'amei 🔥🔥'].map { |text| described_class.for(comment(text)) }).to all(eq(rule))
      expect(described_class.for(comment('apreço'))).to be_nil
      expect(described_class.for(comment(nil))).to be_nil
    end

    it 'takes only the whole comment when the match is exact' do
      rule = automation(match_type: 'exact', keywords: ['Eu quero'])

      expect(described_class.for(comment('eu QUERO!!'))).to eq(rule)
      expect(described_class.for(comment('eu quero saber'))).to be_nil
    end

    it 'prefers the one of the post, then the one with a keyword, then the oldest' do
      automation
      every_post = automation(match_type: 'contains', keywords: ['quero'])
      automation(match_type: 'contains', keywords: ['quero'])
      expect(described_class.for(comment)).to eq(every_post)

      of_post = automation(all_posts: false, post_ids: [instagram_post.id])
      expect(described_class.for(comment)).to eq(of_post)
      expect(described_class.for(comment(instagram_post: create(:instagram_post, inbox: inbox)))).to eq(every_post)
    end

    it 'does not answer with the automation of another inbox' do
      other = create(:channel_instagram, account: inbox.account, auth_type: 'unified_login', expires_at: nil).inbox
      create(:instagram_comment_automation, inbox: other)

      expect(described_class.for(comment)).to be_nil
    end
  end

  describe 'validations' do
    def errors(**)
      described_class.new(inbox: inbox, account: inbox.account, name: 'Teste', all_posts: true, match_type: 'any', direct_text: 'Oi', **)
                     .tap(&:valid?).errors.full_messages
    end

    def invalid(reason, **)
      [I18n.t("instagram_comments.automations.invalid.#{reason}", **)]
    end

    it 'asks for the posts and the keywords that were not said' do
      other_post = create(:instagram_post, inbox: create(:channel_instagram).inbox)

      expect(errors).to be_empty
      expect(errors(all_posts: false)).to eq(invalid(:posts_blank))
      expect(errors(all_posts: false, post_ids: [other_post.id])).to eq(invalid(:posts_unknown))
      expect(errors(match_type: 'contains', keywords: [' '])).to eq(invalid(:keywords_blank))
    end

    it 'asks for something to send, with links that open' do
      link = { title: 'Ver', url: 'https://loja.test' }

      expect(errors(direct_text: ' ')).to eq(invalid(:nothing_to_send))
      expect(errors(direct_text: nil, public_replies: ['Oi'], direct_buttons: [link])).to eq(invalid(:buttons_without_text))
      expect(errors(direct_buttons: [link.merge(url: 'javascript:alert(1)')])).to eq(invalid(:button_url))
      expect(errors(direct_buttons: [link.merge(title: 'x' * 21)])).to eq(invalid(:button_title, count: 20))
    end

    it 'measures the direct with the longest username and the links' do
      expect(errors(direct_text: 'x' * 1000)).to be_empty
      expect(errors(direct_text: "#{'x' * 980}{usuario}")).to eq(invalid(:direct_too_long))
      expect(errors(direct_text: 'x' * 641, direct_buttons: [{ title: 'Ver', url: 'https://loja.test' }]))
        .to eq(invalid(:direct_too_long))
    end
  end
end
