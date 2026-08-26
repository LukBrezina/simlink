require "test_helper"

class DeviceTest < ActiveSupport::TestCase
  test "online? follows ONLINE_WINDOW" do
    assert_not Device.new.online?
    assert Device.new(last_seen_at: 1.minute.ago).online?
    assert Device.new(last_seen_at: Device::ONLINE_WINDOW.ago - 1.second).online? == false
    assert Device.new(last_seen_at: Device::ONLINE_WINDOW.ago + 10.seconds).online?
  end
end
