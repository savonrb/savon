# frozen_string_literal: true

require "spec_helper"

RSpec.describe Savon::LogMessage do
  it "returns the message if it's not XML" do
    message = log_message("hello", [:password], :pretty_print).to_s
    expect(message).to eq("hello")
  end

  it "returns non-XML messages with invalid bytes" do
    message = +"hello\xFF"
    message.force_encoding("UTF-8")

    expect(log_message(message, [:password], :pretty_print).to_s).to eq(message)
  end

  it "returns the message if it shouldn't be filtered or pretty printed" do
    Nokogiri.expects(:XML).never

    message = log_message("<hello/>", [], false).to_s
    expect(message).to eq("<hello/>")
  end

  it "pretty prints a given message" do
    message = log_message("<envelope><body>hello</body></envelope>", [], :pretty_print).to_s

    expect(message).to include("\n<envelope>")
    expect(message).to include("\n  <body>")
  end

  it "filters tags in a given message without pretty printing" do
    message = log_message("<root><password>secret</password></root>", [:password], false).to_s
    expect(message).to include("<password>***FILTERED***</password>")
    expect(message).not_to include("\n  <password>***FILTERED***</password>") # no pretty printing
  end

  it "filters tags in a given message with pretty printing" do
    message = log_message("<root><password>secret</password></root>", [:password], true).to_s
    expect(message).to include("\n  <password>***FILTERED***</password>")
  end

  it "properly applies Proc filter" do
    filter = proc do |document|
      document.xpath('//password').each do |node|
        node.content = "FILTERED"
      end
    end

    message = log_message("<root><password>secret</password></root>", [filter], false).to_s
    expect(message).to include("<password>FILTERED</password>")
  end

  context "when the XML cannot be parsed" do
    # The env prefix is never declared, so Nokogiri reports a namespace error.
    let(:unparseable) { "<env:Envelope><env:Body><password>secret</password></env:Body></env:Envelope>" }

    it "logs a placeholder instead of the message when filters are set" do
      message = log_message(unparseable, [:password], false).to_s
      expect(message).not_to include("secret")
      expect(message).to eq("***FILTERED*** (message could not be parsed, so filters could not be applied)")
    end

    it "logs a placeholder instead of the message when a Proc filter is set" do
      filter = proc { |document| document.xpath("//password").each { |node| node.content = "FILTERED" } }

      message = log_message(unparseable, [filter], :pretty_print).to_s
      expect(message).not_to include("secret")
      expect(message).to eq("***FILTERED*** (message could not be parsed, so filters could not be applied)")
    end

    it "still pretty prints the message when no filters are set" do
      message = log_message("<env:Envelope><env:Body>hello</env:Body></env:Envelope>", [], :pretty_print).to_s
      expect(message).to include("hello")
      expect(message).to include("\n  <env:Body>")
    end
  end

  it "trims a multipart preamble before filtering" do
    multipart = "--MIME_boundary\r\n" \
                "Content-Type: text/xml\r\n" \
                "\r\n" \
                "<root><password>secret</password></root>"

    message = log_message(multipart, [:password], false).to_s
    expect(message).not_to include("--MIME_boundary")
    expect(message).to include("<password>***FILTERED***</password>")
  end

  it "keeps a declaration-less document with blank lines inside it" do
    message = log_message("<root>\n\n<child>secret</child>\n</root>", [:child], false).to_s

    expect(message).to include("<root>")
    expect(message).to include("<child>***FILTERED***</child>")
    expect(message).not_to include("secret")
  end

  it "filters a multipart body whose XML part follows a long whitespace run" do
    padding = " " * 50_000
    multipart = "--MIME_boundary\r\n" \
                "Content-ID: <soap-request-body@soap>\r\n" \
                "Content-Type: text/xml\r\n" \
                "\r\n" \
                "#{padding}<root><password>secret</password></root>"

    message = log_message(multipart, [:password], false).to_s
    expect(message).to include("<password>***FILTERED***</password>")
    expect(message).not_to include("secret")
  end

  it "finds the XML part past a preamble before the headers" do
    multipart = "preamble\r\n" \
                "\r\n" \
                "--MIME_boundary\r\n" \
                "Content-ID: <soap-request-body@soap>\r\n" \
                "Content-Type: text/xml\r\n" \
                "\r\n" \
                "<root><password>secret</password></root>"

    message = log_message(multipart, [:password], false).to_s
    expect(message).to include("<password>***FILTERED***</password>")
    expect(message).not_to include("secret")
  end

  it "finds the XML part of a nested multipart body" do
    multipart = "--outer\r\n" \
                "Content-ID: <outer@example>\r\n" \
                "Content-Type: multipart/related\r\n" \
                "\r\n" \
                "--inner\r\n" \
                "Content-ID: <inner@example>\r\n" \
                "Content-Type: text/xml\r\n" \
                "\r\n" \
                "<root><password>secret</password></root>"

    message = log_message(multipart, [:password], false).to_s
    expect(message).to include("<password>***FILTERED***</password>")
    expect(message).not_to include("secret")
  end

  it "trims a multipart preamble before pretty printing" do
    multipart = "--MIME_boundary\r\n" \
                "Content-Type: text/xml\r\n" \
                "\r\n" \
                "<envelope><body>hello</body></envelope>"

    message = log_message(multipart, [], :pretty_print).to_s
    expect(message).not_to include("--MIME_boundary")
    expect(message).to include("\n<envelope>")
    expect(message).to include("\n  <body>")
  end

  def log_message(*args)
    Savon::LogMessage.new(*args)
  end
end
