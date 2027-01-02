require 'rails_helper'

RSpec.describe Imap::Connection do
  let(:imap) { instance_double(Net::IMAP, logout: nil, disconnect: nil) }

  it 'says goodbye to the server and closes the socket' do
    described_class.close(imap)

    expect(imap).to have_received(:logout).ordered
    expect(imap).to have_received(:disconnect).ordered
  end

  it 'closes the socket when the goodbye fails' do
    allow(imap).to receive(:logout).and_raise(IOError)

    expect { described_class.close(imap) }.not_to raise_error
    expect(imap).to have_received(:disconnect)
  end

  it 'does not wait for a server that stopped answering' do
    stub_const('Imap::Connection::LOGOUT_TIMEOUT', 0.05)
    allow(imap).to receive(:logout) { sleep 5 }
    started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    described_class.close(imap)

    expect(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at).to be < 2
    expect(imap).to have_received(:disconnect)
  end

  it 'never breaks the caller' do
    allow(imap).to receive(:disconnect).and_raise(Errno::ENOTCONN)

    expect { described_class.close(imap) }.not_to raise_error
    expect { described_class.close(nil) }.not_to raise_error
  end
end
