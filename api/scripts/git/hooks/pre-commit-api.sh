#!/usr/bin/env sh
set -e
# api/hooks/pre-commit-api.sh
# Called by .git/hooks/pre-commit when api/ files are staged



cd api

echo "Running Spring Java Format..."
mvn io.spring.javaformat:spring-javaformat-maven-plugin:apply \
  --no-transfer-progress -q

echo "Running Checkstyle..."
mvn checkstyle:check --no-transfer-progress -q

echo "API checks passed."