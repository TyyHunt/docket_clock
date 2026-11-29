module Dockets
  module Clock
    def self.now
      Setting.pick(:demo_clock) || Time.current
    end
  end
end
