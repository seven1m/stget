ENV["MT_NO_PLUGINS"] = "1"
ENV['MT_CPU'] = '1'
require 'minitest/autorun'
require 'open3'
require 'tmpdir'
require 'json'

CLI = File.expand_path('../build/stget', __dir__)
