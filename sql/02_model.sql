-- Claude Sonnet 4.6 hosted by Confluent, no API key needed.
CREATE MODEL IF NOT EXISTS `rescue_llm`
INPUT (prompt STRING)
OUTPUT (response STRING)
WITH (
  'provider' = 'confluent',
  'task' = 'text_generation',
  'confluent.model' = 'anthropic.claude-sonnet-4-6',
  'confluent.params.max_tokens' = '2000'
);
