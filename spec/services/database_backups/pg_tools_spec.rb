require 'rails_helper'

RSpec.describe DatabaseBackups::PgTools do
  let(:success) { instance_double(Process::Status, success?: true) }
  let(:failure) { instance_double(Process::Status, success?: false) }
  let(:listing) do
    <<~LIST
      ;
      ; Archive created at 2027-01-20 07:00:05 UTC
      215; 1259 16386 TABLE public accounts postgres
      3901; 0 16386 TABLE DATA public accounts postgres
      3902; 0 16400 TABLE DATA public users postgres
    LIST
  end

  it 'runs pg_dump in custom format with the app connection and no password in the arguments' do
    allow(Open3).to receive(:capture3).and_return(['', '', success])

    described_class.dump('/tmp/x.dump')

    expect(Open3).to have_received(:capture3) do |env, *command|
      expect(command).to eq(['pg_dump', '--format=custom', '--no-password', '--file=/tmp/x.dump'])
      expect(env['PGDATABASE']).to eq(ActiveRecord::Base.connection_db_config.database)
      expect(command.join(' ')).not_to include(env['PGPASSWORD'].to_s) if env['PGPASSWORD'].present?
    end
  end

  it 'counts the tables with data and reads every entry' do
    allow(Open3).to receive(:capture3).and_return([listing, '', success])

    expect(described_class.verify('/tmp/x.dump')).to eq(2)
    expect(Open3).to have_received(:capture3).with(anything, 'pg_restore', '--list', '/tmp/x.dump')
    expect(Open3).to have_received(:capture3).with(anything, 'pg_restore', '--file=/dev/null', '/tmp/x.dump')
  end

  it 'rejects a copy without table data' do
    allow(Open3).to receive(:capture3).and_return([";\n", '', success])

    expect { described_class.verify('/tmp/x.dump') }.to raise_error(described_class::Error, /dados/)
  end

  it 'raises with a short message and no password when the program fails' do
    allow(Open3).to receive(:capture3).and_return(['', 'connection failed: password=hunter2 rejected', failure])

    expect { described_class.dump('/tmp/x.dump') }.to raise_error(described_class::Error) { |error|
      expect(error.message).to include('pg_dump falhou')
      expect(error.message).not_to include('hunter2')
    }
  end

  it 'explains when the program is missing' do
    allow(Open3).to receive(:capture3).and_raise(Errno::ENOENT)

    expect { described_class.dump('/tmp/x.dump') }.to raise_error(described_class::Error, /não está instalado/)
  end
end
