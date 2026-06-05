FROM ruby:3.3-slim

ENV BUNDLE_PATH=/usr/local/bundle \
    RACK_ENV=production \
    PORT=8080

RUN apt-get update -qq \
 && apt-get install -y --no-install-recommends build-essential \
 && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY Gemfile ./
RUN bundle install

COPY . .

EXPOSE 8080
CMD ["bundle", "exec", "rackup", "-o", "0.0.0.0", "-p", "8080"]
