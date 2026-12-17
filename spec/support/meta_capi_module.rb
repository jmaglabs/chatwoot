# The "CAPI da Meta" module is off by default (MetaCapi::Gate). Specs that
# exercise the sending path turn it on with this context.
RSpec.shared_context 'with the Meta CAPI module on' do
  before { allow(MetaCapi::Gate).to receive(:module_on?).and_return(true) }
end
