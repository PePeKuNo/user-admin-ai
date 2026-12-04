# Stands in for the OpenAI-compatible client in tests: returns queued responses and records requests.
class FakeAI
  attr_reader :requests

  def initialize(*responses)
    @responses = responses
    @requests = []
  end

  def chat = self
  def completions = self

  def create(**params)
    @requests << params.merge(messages: params[:messages].deep_dup)
    response = @responses.shift or raise "FakeAI: no response queued"
    raise response if response.is_a?(Exception)

    OpenAI::Internal::Type::Converter.coerce(OpenAI::Models::Chat::ChatCompletion, {
      id: "c#{@requests.size}", object: "chat.completion", created: 0, model: params[:model],
      choices: [ { index: 0, logprobs: nil, **response } ]
    })
  end

  def self.tool_call(name, input, id: "call_#{name}")
    { finish_reason: "tool_calls", message: { role: "assistant", content: nil, refusal: nil,
      tool_calls: [ { id: id, type: "function", function: { name: name, arguments: input.to_json },
                      extra_content: { google: { thought_signature: "sig-#{id}" } } } ] } }
  end

  def self.text(text)
    { finish_reason: "stop", message: { role: "assistant", content: text, refusal: nil } }
  end
end
