# frozen_string_literal: true

require_relative "../twiddle"

module Twiddle
  module RBGL
    class Attachment
      attr_reader :ui

      def initialize(window, font: nil, scale: 1.0)
        @window = window
        clipboard = window if window.respond_to?(:clipboard_available?) && window.clipboard_available?
        @ui = Context.new(font: font, scale: scale, clipboard: clipboard)
      end

      def frame(events: @window.poll_events_raw)
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        delta_time = now - (@shown_at || now)
        @shown_at = now
        @ui.frame(events: events, delta_time: delta_time) { |context| yield context }
      end

      # Tell whether the program should ignore the mouse or the keyboard in this frame.
      def wants_mouse? = @ui.wants_mouse?
      def wants_keyboard? = @ui.wants_keyboard?

      def render_to(image = nil)
        image ||= Tessel::Image.new(@window.width, @window.height)
        @ui.render(image)
        @window.set_pixels(image.bytes)
        image
      end
    end

    def self.attach(window, font: nil, scale: 1.0)
      Attachment.new(window, font: font, scale: scale)
    end
  end
end
