require 'rails_helper'

RSpec.describe Crm::Followups::StepGraph do
  def step(id, type, fields = {})
    { 'id' => id, 'type' => type }.merge(fields)
  end

  def exits(graph)
    graph.blocks.to_h { |block| [block['id'], described_class.exits(block).to_h] }
  end

  describe 'steps saved as a tree' do
    let(:tree) do
      [
        step('w1', 'wait'),
        step('c1', 'condition',
             'yes' => [step('m1', 'send_message'), step('r1', 'classify_reply',
                                                        'categories' => [{ 'key' => 'cat_1' }, { 'key' => 'cat_2' }],
                                                        'branches' => { 'cat_1' => [step('e1', 'end')], 'other' => [],
                                                                        'no_reply' => [step('b1', 'repeat', 'target_step_id' => 'm1')] })],
             'no' => []),
        step('m2', 'send_message')
      ]
    end
    let(:graph) { described_class.new(tree) }

    it 'keeps the ids and goes on after the branches, also from empty and missing ones' do
      expect(graph.first_step_id).to eq('w1')
      expect(graph.size).to eq(7)
      expect(exits(graph)).to eq(
        'w1' => { 'next' => 'c1' },
        'c1' => { 'yes' => 'm1', 'no' => 'm2' },
        'm1' => { 'next' => 'r1' },
        'r1' => { 'cat_1' => 'e1', 'cat_2' => 'm2', 'other' => 'm2', 'no_reply' => 'b1' },
        'e1' => {},
        'b1' => { 'next' => 'm2' },
        'm2' => { 'next' => nil }
      )
      expect(graph.loop_id).to be_nil
      expect(graph.loose_ids).to eq([])
    end

    it 'does not change the saved steps and reads its own result the same way' do
      before = tree.deep_dup
      saved = graph.to_h

      expect(tree).to eq(before)
      expect(described_class.new(saved.deep_dup).to_h).to eq(saved)
    end
  end

  it 'reads an empty or broken value as no steps' do
    [nil, [], {}, 'x', { 'start' => 'm1', 'blocks' => 'x' }].each do |steps|
      graph = described_class.new(steps)
      expect([graph.first_step_id, graph.size]).to eq([nil, 0])
    end
  end

  it 'knows the steps that never run and the one that closes a loop' do
    blocks = [step('a', 'wait', 'next' => 'b'), step('b', 'wait'), step('c', 'wait', 'next' => 'd'), step('d', 'wait', 'next' => 'c')]
    graph = described_class.new('start' => 'a', 'blocks' => blocks)

    expect(graph.loose_ids).to eq(%w[c d])
    expect(graph.loop_id).to eq('d')
    expect(graph.ids_from('a')).to match_array(%w[a b])
  end
end
