# frozen_string_literal: true

# rubocop:disable RSpec/LeakyLocalVariable

require 'spec_helper_acceptance'

describe 'chrony configuration:' do
  config_file = case fact('os.family')
                when 'RedHat', 'Archlinux', 'Suse'
                  '/etc/chrony.conf'
                else
                  '/etc/chrony/chrony.conf'
                end
  keys_file = case fact('os.family')
              when 'RedHat', 'Archlinux', 'Suse'
                '/etc/chrony.keys'
              else
                '/etc/chrony/chrony.keys'
              end
  chronyd = (fact('os.family') == 'Archlinux') ? '/usr/bin/chronyd' : '/usr/sbin/chronyd'
  config_parse = "#{chronyd} -p -f #{config_file}"
  service_name = %w[RedHat Archlinux].include?(fact('os.family')) ? 'chronyd' : 'chrony'

  if fact('os.family') == 'Debian'
    describe 'with the module defaults from its Hiera data' do
      # -x keeps chronyd from stepping the container's clock in acceptance.
      let(:manifest) { "class { 'chrony': options => '-F 0 -x' }" }

      it_behaves_like 'an idempotent resource'

      describe file(config_file) do
        its(:content) { is_expected.to match(%r{^driftfile /var/lib/chrony/chrony\.drift$}) }
        its(:content) { is_expected.to match(%r{^makestep 1 3$}) }
        its(:content) { is_expected.to match(%r{^maxupdateskew 100\.0$}) }
        its(:content) { is_expected.to match(%r{^ntsdumpdir /var/lib/chrony$}) }
        its(:content) { is_expected.to match(%r{^confdir /etc/chrony/conf\.d$}) }
        its(:content) { is_expected.to match(%r{^sourcedir /run/chrony-dhcp$}) }
        its(:content) { is_expected.to match(%r{^sourcedir /etc/chrony/sources\.d$}) }
      end

      describe command(config_parse) do
        its(:exit_status) { is_expected.to eq 0 }
      end
    end
  end

  describe 'with non-default NTP sources and daemon options' do
    let(:manifest) do
      <<~PP
        class { 'chrony':
          options          => '-F 0 -x',
          servers          => {
            '192.0.2.1' => ['iburst', 'prefer'],
            '192.0.2.2' => [],
          },
          pools            => { 'pool.example.com' => ['iburst', 'maxsources 2'] },
          peers            => { '192.0.2.3' => ['iburst'] },
          queryhosts       => ['192.168/16'],
          denyqueryhosts   => ['10.0/16'],
          port             => 1123,
          cmdport          => 257,
          bindaddress      => ['127.0.0.1'],
          bindacqaddress   => ['127.0.0.1'],
          bindcmdaddress   => ['127.0.0.1'],
          makestep_seconds => 1000,
          makestep_updates => 10,
          driftfile        => '/var/lib/chrony/chrony.acceptance.drift',
          stratumweight    => 0,
          logchange        => 1.0,
          rtcsync          => false,
        }
      PP
    end

    it_behaves_like 'an idempotent resource'

    describe file(config_file) do
      its(:content) { is_expected.to match(%r{^server 192\.0\.2\.1 iburst prefer$}) }
      its(:content) { is_expected.to match(%r{^server 192\.0\.2\.2$}) }
      its(:content) { is_expected.to match(%r{^pool pool\.example\.com iburst maxsources 2$}) }
      its(:content) { is_expected.to match(%r{^peer 192\.0\.2\.3 iburst$}) }
      its(:content) { is_expected.to match(%r{^allow 192\.168/16$}) }
      its(:content) { is_expected.to match(%r{^deny 10\.0/16$}) }
      its(:content) { is_expected.to match(%r{^port 1123$}) }
      its(:content) { is_expected.to match(%r{^cmdport 257$}) }
      its(:content) { is_expected.to match(%r{^bindaddress 127\.0\.0\.1$}) }
      its(:content) { is_expected.to match(%r{^bindacqaddress 127\.0\.0\.1$}) }
      its(:content) { is_expected.to match(%r{^bindcmdaddress 127\.0\.0\.1$}) }
      its(:content) { is_expected.to match(%r{^makestep 1000 10$}) }
      its(:content) { is_expected.to match(%r{^driftfile /var/lib/chrony/chrony\.acceptance\.drift$}) }
      its(:content) { is_expected.to match(%r{^stratumweight 0$}) }
      its(:content) { is_expected.to match(%r{^logchange 1\.0$}) }
      its(:content) { is_expected.not_to match(%r{^rtcsync$}) }
    end

    describe command(config_parse) do
      its(:exit_status) { is_expected.to eq 0 }
      its(:stdout) { is_expected.to match(%r{^server 192\.0\.2\.1 iburst prefer$}) }
      its(:stdout) { is_expected.to match(%r{^peer 192\.0\.2\.3 iburst$}) }
    end

    describe service(service_name) do
      it { is_expected.to be_enabled }
      it { is_expected.to be_running }
    end

    describe command('chronyc -n -p 257 tracking') do
      its(:exit_status) { is_expected.to eq 0 }
      its(:stdout) { is_expected.to match(%r{^Reference ID}) }
    end

    describe command('chronyc -n -p 257 sources') do
      its(:exit_status) { is_expected.to eq 0 }
      its(:stdout) { is_expected.to match(%r{^MS Name/IP address}) }
      its(:stdout) { is_expected.to match(%r{192\.0\.2\.1}) }
      its(:stdout) { is_expected.to match(%r{192\.0\.2\.2}) }
    end
  end

  describe 'with servers given as an array' do
    let(:manifest) do
      <<~PP
        class { 'chrony':
          options => '-F 0 -x',
          servers => ['192.0.2.4', '192.0.2.5'],
        }
      PP
    end

    it_behaves_like 'an idempotent resource'

    describe file(config_file) do
      its(:content) { is_expected.to match(%r{^server 192\.0\.2\.4 iburst$}) }
      its(:content) { is_expected.to match(%r{^server 192\.0\.2\.5 iburst$}) }
    end

    describe command(config_parse) do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  describe 'with managed keys and a command password' do
    keys_group = case fact('os.family')
                 when 'Debian'
                   '_chrony'
                 when 'RedHat', 'Suse'
                   'chrony'
                 else
                   'root'
                 end

    let(:manifest) do
      <<~PP
        class { 'chrony':
          options          => '-F 0 -x',
          chrony_password  => 'acceptance-secret',
          commandkey       => 1,
          keys             => ['25 SHA1 HEX:1dc764e0791b11fa67efc7ecbc4b0d73f68a070c'],
          config_keys_mode => '0600',
        }
      PP
    end

    it_behaves_like 'an idempotent resource'

    describe file(keys_file) do
      it { is_expected.to be_file }
      its(:mode) { is_expected.to eq '600' }
      its(:owner) { is_expected.to eq 'root' }
      its(:group) { is_expected.to eq keys_group }
      its(:content) { is_expected.to match(%r{^1 acceptance-secret$}) }
      its(:content) { is_expected.to match(%r{^25 SHA1 HEX:1dc764e0791b11fa67efc7ecbc4b0d73f68a070c$}) }
    end

    describe file(config_file) do
      its(:content) { is_expected.to match(%r{^keyfile #{Regexp.escape(keys_file)}$}) }
    end

    describe command(config_parse) do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  describe 'with config_keys disabled' do
    let(:manifest) do
      <<~PP
        class { 'chrony':
          options     => '-F 0 -x',
          config_keys => '',
        }
      PP
    end

    it_behaves_like 'an idempotent resource'

    describe file(config_file) do
      its(:content) { is_expected.not_to match(%r{^keyfile }) }
    end

    describe command(config_parse) do
      its(:exit_status) { is_expected.to eq 0 }
    end
  end

  if fact('os.family') == 'Debian'
    describe 'with confdir and sourcedir drop-in files' do
      let(:manifest) do
        <<~PP
          file { ['/etc/chrony/conf.d.local', '/etc/chrony/sources.d.local']:
            ensure => directory,
          }

          file { '/etc/chrony/conf.d/zz-acceptance.conf':
            content => "server 192.0.2.10 iburst\\n",
          }

          file { '/etc/chrony/sources.d/zz-acceptance.sources':
            content => "server 192.0.2.11 iburst\\n",
          }

          class { 'chrony':
            options   => '-F 0 -x',
            confdir   => ['/etc/chrony/conf.d', '/etc/chrony/conf.d.local'],
            sourcedir => ['/run/chrony-dhcp', '/etc/chrony/sources.d', '/etc/chrony/sources.d.local'],
          }
        PP
      end

      it_behaves_like 'an idempotent resource'

      describe file(config_file) do
        its(:content) { is_expected.to match(%r{^confdir /etc/chrony/conf\.d$}) }
        its(:content) { is_expected.to match(%r{^confdir /etc/chrony/conf\.d\.local$}) }
        its(:content) { is_expected.to match(%r{^sourcedir /run/chrony-dhcp$}) }
        its(:content) { is_expected.to match(%r{^sourcedir /etc/chrony/sources\.d$}) }
        its(:content) { is_expected.to match(%r{^sourcedir /etc/chrony/sources\.d\.local$}) }
      end

      describe command(config_parse) do
        its(:exit_status) { is_expected.to eq 0 }
        its(:stdout) { is_expected.to match(%r{^server 192\.0\.2\.10 iburst$}) }
      end
    end
  end
end
# rubocop:enable RSpec/LeakyLocalVariable
