require 'rails_helper'

RSpec.describe Whatsapp::TemplateContentRendererService do
  let(:content) { 'Hello {{1}}, {{ named }} and {{2}}. {{contact.name}} `{{contact.name}}`' }
  let(:body_params) { { '1' => '{{contact.name}}', 'named' => 'plain' } }
  let(:drops) { { 'contact' => { 'name' => 'Ana' } } }
  let(:value_renderer) { ->(value) { value.is_a?(String) ? Liquid::Template.parse(value).render(drops) : value } }

  def rendered(content, body_params, **renderers)
    described_class.new(content: content, body_params: body_params, **renderers).perform
  end

  describe '#perform' do
    context 'with the renderers of a text written by a person' do
      let(:renderers) { { value_renderer: value_renderer, message_drops: drops } }

      it 'fills the variables in the values and in the rest of the text' do
        expect(rendered(content, body_params, **renderers)).to eq('Hello Ana, plain and {{2}}. Ana `{{contact.name}}`')
      end

      it 'does not fill again what a value brought' do
        drops['contact']['name'] = '{{contact.name}} {{named}}'

        expect(rendered(content, body_params, **renderers))
          .to eq('Hello {{contact.name}} {{named}}, plain and {{2}}. {{contact.name}} {{named}} `{{contact.name}}`')
      end
    end

    context 'without renderers' do
      it 'fills only the placeholders of the template, with the values as written' do
        expect(rendered(content, body_params)).to eq('Hello {{contact.name}}, plain and {{2}}. {{contact.name}} `{{contact.name}}`')
      end

      it 'does not fill a placeholder again from inside a value' do
        expect(rendered('{{1}} / {{2}}', { '1' => '{{2}} {% if true %}x{% endif %}', '2' => 'two' })).to eq('{{2}} {% if true %}x{% endif %} / two')
      end

      it 'keeps what is not a placeholder of the template' do
        text = '{{ contact.name }} {% if true %}x{% endif %} {{1 | upcase}} {{Name}}'

        expect(rendered(text, { '1' => 'one' })).to eq(text)
      end

      it 'shows a value the way it is sent' do
        price = { 'type' => 'currency', 'fallback_value' => '$10', 'code' => 'USD', 'amount_1000' => 10_000 }

        expect(rendered('{{1}} / {{2}}', { '1' => %(<b>"5" o'clock</b>), '2' => price })).to eq('b5 oclock/b / $10')
      end
    end
  end
end
