FROM ruby:3.3-slim

WORKDIR /app
COPY subscriber.rb .

# Pure stdlib — no gems to install.
CMD ["ruby", "subscriber.rb"]
