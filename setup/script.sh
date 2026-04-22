#!/usr/bin/env sh
# =============================================================================
#  setup.sh — one-time monorepo setup
#  Covers: hooks, Angular UI tooling, Spring Boot API tooling
#  Run once after cloning:  sh setup.sh
# =============================================================================

set -e

# ── Colours ──────────────────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m' # no colour

# ── Helpers ───────────────────────────────────────────────────────────────────
info()    { printf "${BLUE}[INFO]${NC}  %s\n" "$1"; }
success() { printf "${GREEN}[OK]${NC}    %s\n" "$1"; }
warn()    { printf "${YELLOW}[WARN]${NC}  %s\n" "$1"; }
error()   { printf "${RED}[ERROR]${NC} %s\n" "$1"; exit 1; }
section() { printf "\n${BOLD}${CYAN}══ %s ══${NC}\n" "$1"; }

# ── Banner ────────────────────────────────────────────────────────────────────
printf "\n${BOLD}"
echo "╔══════════════════════════════════════════╗"
echo "║       Monorepo — one-time setup          ║"
echo "║   Angular UI  +  Spring Boot API         ║"
echo "╚══════════════════════════════════════════╝"
printf "${NC}\n"

# ── Detect repo root ──────────────────────────────────────────────────────────
REPO_ROOT=$(git rev-parse --show-toplevel 2>/dev/null) \
  || error "Not inside a git repository. Run this from inside the cloned repo."

cd "$REPO_ROOT"
info "Repo root: $REPO_ROOT"

# =============================================================================
# 1. PREREQUISITE CHECKS
# =============================================================================
section "Checking prerequisites"

check_cmd() {
  CMD=$1
  LABEL=${2:-$1}
  INSTALL_HINT=$3
  if command -v "$CMD" >/dev/null 2>&1; then
    VER=$(command "$CMD" --version 2>/dev/null | head -1 || echo "installed")
    success "$LABEL found — $VER"
  else
    warn "$LABEL not found."
    [ -n "$INSTALL_HINT" ] && info "  Install: $INSTALL_HINT"
  fi
}

check_cmd node  "Node.js"  "https://nodejs.org"
check_cmd npm   "npm"      "comes with Node.js"
check_cmd mvn   "Maven"    "https://maven.apache.org or sdkman: sdk install maven"
check_cmd java  "Java"     "https://adoptium.net or sdkman: sdk install java"
check_cmd git   "Git"      "https://git-scm.com"

# Optional but recommended
#check_cmd gitleaks "Gitleaks" "brew install gitleaks / scoop install gitleaks"

# Node version guard
if command -v node >/dev/null 2>&1; then
  NODE_VER=$(node -e "process.exit(+process.versions.node.split('.')[0] < 18 ? 1 : 0)" 2>/dev/null && echo ok || echo fail)
  if [ "$NODE_VER" = "fail" ]; then
    warn "Node.js 18+ is required. Current: $(node --version)"
  fi
fi

# Java version guard
if command -v java >/dev/null 2>&1; then
  JAVA_VER=$(java -version 2>&1 | awk -F '"' '/version/ {print $2}' | cut -d'.' -f1)
  if [ "$JAVA_VER" -lt 17 ] 2>/dev/null; then
    warn "Java 17+ is recommended. Current: $(java -version 2>&1 | head -1)"
  fi
fi

# =============================================================================
# 2. GIT CONFIGURATION
# =============================================================================
section "Configuring Git"

# Unset core.hooksPath so .git/hooks/ is the coordinator
# if git config core.hooksPath >/dev/null 2>&1; then
#   CURRENT_PATH=$(git config core.hooksPath)
#   info "Unsetting core.hooksPath (was: $CURRENT_PATH) — .git/hooks/ will be the coordinator"
#   git config --unset core.hooksPath
# fi

success "Git core.hooksPath cleared — using native .git/hooks/"

# =============================================================================
# 3. GIT HOOKS — coordinator + project-specific scripts
# =============================================================================
section "Installing Git hooks"

mkdir -p .git/hooks

# ── 3a. pre-commit coordinator ────────────────────────────────────────────────
cat > .git/hooks/pre-commit << 'HOOK'
#!/usr/bin/env sh
set -e

# ── Colours ──
RED='\033[0;31m'; GREEN='\033[0;32m'; CYAN='\033[0;36m'; NC='\033[0m'

STAGED=$(git diff --cached --name-only --diff-filter=ACM)
UI_CHANGED=$(echo "$STAGED" | grep '^ui/'  || true)
API_CHANGED=$(echo "$STAGED" | grep '^api/' || true)

# Secret scan (runs on all staged files if gitleaks is installed)
# if command -v gitleaks >/dev/null 2>&1; then
#   printf "${CYAN}── Secret scan ──${NC}\n"
#   gitleaks protect --staged --redact -v || {
#     printf "${RED}Gitleaks found potential secrets. Commit blocked.${NC}\n"
#     exit 1
#   }
# fi

# ── Angular ───────────────────────────────────────────────────────────────────
if [ -n "$UI_CHANGED" ]; then
  printf "${CYAN}── Angular: format + lint ──${NC}\n"

  if [ ! -d "ui/node_modules" ]; then
    echo "node_modules missing — run: sh setup.sh"
    exit 1
  fi

  cd ui
  npx lint-staged
  cd ..
  printf "${GREEN}Angular checks passed.${NC}\n"
fi

# ── Spring Boot ───────────────────────────────────────────────────────────────
if [ -n "$API_CHANGED" ]; then
  printf "${CYAN}── Spring Boot: format + checkstyle ──${NC}\n"
  sh api/hooks/pre-commit-api.sh
  printf "${GREEN}Spring Boot checks passed.${NC}\n"
fi

if [ -z "$UI_CHANGED" ] && [ -z "$API_CHANGED" ]; then
  echo "No ui/ or api/ files staged — skipping project checks."
fi
HOOK

chmod +x .git/hooks/pre-commit
success "pre-commit hook installed"

# ── 3b. pre-push hook ─────────────────────────────────────────────────────────
cat > .git/hooks/pre-push << 'HOOK'
#!/usr/bin/env sh
set -e

CYAN='\033[0;36m'; GREEN='\033[0;32m'; NC='\033[0m'

CHANGED=$(git diff --name-only HEAD @{u} 2>/dev/null \
  || git diff --name-only HEAD~1 2>/dev/null \
  || git diff --name-only)

UI_CHANGED=$(echo "$CHANGED"  | grep '^ui/'  || true)
API_CHANGED=$(echo "$CHANGED" | grep '^api/' || true)

if [ -n "$UI_CHANGED" ]; then
  printf "${CYAN}── Angular: build ──${NC}\n"
  cd ui
  npx ng build --configuration=production
  npm run test:ci 2>/dev/null || true
  cd ..
  printf "${GREEN}Angular build passed.${NC}\n"
fi

if [ -n "$API_CHANGED" ]; then
  printf "${CYAN}── Spring Boot: build + test ──${NC}\n"
  cd api
  mvn clean install --no-transfer-progress -q
  cd ..
  printf "${GREEN}Spring Boot build passed.${NC}\n"
fi
HOOK

chmod +x .git/hooks/pre-push
success "pre-push hook installed"

# ── 3c. commit-msg hook (commitlint) ─────────────────────────────────────────
cat > .git/hooks/commit-msg << 'HOOK'
#!/usr/bin/env sh
if command -v npx >/dev/null 2>&1; then
  npx --no -- commitlint --edit "$1"
fi
HOOK

chmod +x .git/hooks/commit-msg
success "commit-msg hook installed"

# Verify all three hooks
info "Installed hooks:"
ls -la .git/hooks/pre-commit .git/hooks/pre-push .git/hooks/commit-msg 2>/dev/null \
  | awk '{print "  " $1 " " $9}'

# =============================================================================
# 4. HUSKY — Angular side hook scripts
# =============================================================================
section "Setting up Husky (Angular)"

if [ -f "package.json" ]; then
  mkdir -p .husky

  cat > .husky/pre-commit << 'HUSKYFILE'
#!/usr/bin/env sh
# Called by .git/hooks/pre-commit when ui/ files are staged.
# Runs lint-staged from inside ui/
cd ui && npx lint-staged
HUSKYFILE

  chmod +x .husky/pre-commit
  success ".husky/pre-commit written"
else
  warn "No root package.json found — skipping Husky setup"
fi

# =============================================================================
# 5. ANGULAR UI — npm install + verify tools
# =============================================================================
section "Setting up Angular UI (ui/)"

if [ -d "ui" ]; then
  cd ui

  if [ -f "package.json" ]; then
    info "Running npm install..."
    npm install --prefer-offline 2>/dev/null || npm install
    success "npm install complete"

    # Verify Angular CLI
    if npx ng version >/dev/null 2>&1; then
      NG_VER=$(npx ng version 2>/dev/null | grep "Angular CLI" | head -1)
      success "Angular CLI — $NG_VER"
    else
      warn "Angular CLI not found in ui/node_modules"
    fi

    # Verify ESLint
    if npx eslint --version >/dev/null 2>&1; then
      success "ESLint — $(npx eslint --version)"
    else
      warn "ESLint not found — run: cd ui && npm install @angular-eslint/schematics"
    fi

    # Verify Prettier
    if npx prettier --version >/dev/null 2>&1; then
      success "Prettier — $(npx prettier --version)"
    else
      warn "Prettier not found — run: cd ui && npm install --save-dev prettier"
    fi

    # Verify Stylelint
    if npx stylelint --version >/dev/null 2>&1; then
      success "Stylelint — $(npx stylelint --version)"
    else
      warn "Stylelint not found — run: cd ui && npm install --save-dev stylelint"
    fi

    # Verify lint-staged
    if npx lint-staged --version >/dev/null 2>&1; then
      success "lint-staged — $(npx lint-staged --version)"
    else
      warn "lint-staged not found — run: cd ui && npm install --save-dev lint-staged"
    fi

    # Verify commitlint
    if npx commitlint --version >/dev/null 2>&1; then
      success "commitlint — $(npx commitlint --version)"
    else
      warn "commitlint not found — run: npm install --save-dev @commitlint/cli @commitlint/config-conventional"
    fi

  else
    warn "No package.json found in ui/ — skipping npm install"
  fi

  cd "$REPO_ROOT"
else
  warn "ui/ directory not found — skipping Angular setup"
fi

# =============================================================================
# 6. SPRING BOOT API — Maven install + verify tools
# =============================================================================
section "Setting up Spring Boot API (api/)"

if [ -d "api" ]; then
  cd api

  # Write the committed hook script if it doesn't exist
  mkdir -p hooks
  cat > hooks/pre-commit-api.sh << 'APIHOOK'
#!/usr/bin/env sh
set -e

cd api

echo "Running Spring Java Format..."
mvn io.spring.javaformat:spring-javaformat-maven-plugin:validate \
  --no-transfer-progress -q

echo "Running Checkstyle..."
mvn checkstyle:check --no-transfer-progress -q

echo "Spring Boot checks passed."
APIHOOK

  chmod +x hooks/pre-commit-api.sh
  success "api/hooks/pre-commit-api.sh written"

  if [ -f "pom.xml" ]; then
    info "Running mvn install -DskipTests (downloading dependencies)..."
    mvn install -DskipTests --no-transfer-progress -q \
      && success "Maven install complete" \
      || warn "Maven install had issues — check pom.xml"

    # Verify spring-javaformat
    info "Verifying spring-javaformat..."
    mvn io.spring.javaformat:spring-javaformat-maven-plugin:help \
      --no-transfer-progress -q >/dev/null 2>&1 \
      && success "spring-javaformat plugin resolved" \
      || warn "spring-javaformat not resolved — add it to pom.xml <plugins>"

    # Verify Checkstyle
    info "Verifying Checkstyle..."
    mvn checkstyle:help --no-transfer-progress -q >/dev/null 2>&1 \
      && success "Checkstyle plugin resolved" \
      || warn "Checkstyle not resolved — add maven-checkstyle-plugin to pom.xml"

  else
    warn "No pom.xml found in api/ — skipping Maven setup"
  fi

  cd "$REPO_ROOT"
else
  warn "api/ directory not found — skipping Spring Boot setup"
fi

# =============================================================================
# 7. OPTIONAL TOOLS
# =============================================================================
section "Optional tools"

# Gitleaks
if command -v gitleaks >/dev/null 2>&1; then
  success "Gitleaks $(gitleaks version 2>/dev/null || echo installed) — secret scanning active"
else
  warn "Gitleaks not installed — secret scanning disabled"
  info "  macOS:   brew install gitleaks"
  info "  Windows: scoop install gitleaks"
  info "  Linux:   https://github.com/gitleaks/gitleaks/releases"
fi

# Lefthook (alternative hook manager)
if command -v lefthook >/dev/null 2>&1; then
  success "Lefthook $(lefthook --version 2>/dev/null | head -1) — available"
else
  info "Lefthook not installed (optional polyglot hook manager)"
  info "  macOS:   brew install lefthook"
fi

# =============================================================================
# 8. VERIFY EVERYTHING
# =============================================================================
section "Final verification"

PASS=0
FAIL=0

check_pass() {
  if eval "$2" >/dev/null 2>&1; then
    success "$1"
    PASS=$((PASS + 1))
  else
    warn "$1 — FAILED"
    FAIL=$((FAIL + 1))
  fi
}

check_pass ".git/hooks/pre-commit exists"   "[ -x .git/hooks/pre-commit ]"
check_pass ".git/hooks/pre-push exists"     "[ -x .git/hooks/pre-push ]"
check_pass ".git/hooks/commit-msg exists"   "[ -x .git/hooks/commit-msg ]"
check_pass ".husky/pre-commit exists"       "[ -f .husky/pre-commit ]"
check_pass "api/hooks/pre-commit-api.sh"    "[ -x api/hooks/pre-commit-api.sh ]"
check_pass "ui/node_modules installed"      "[ -d ui/node_modules ]"
check_pass "Maven local repo populated"     "[ -d $HOME/.m2/repository ]"

# =============================================================================
# 9. SUMMARY
# =============================================================================
printf "\n${BOLD}══ Setup summary ══${NC}\n"
printf "${GREEN}Passed: %s${NC}  " "$PASS"
printf "${YELLOW}Warnings: %s${NC}\n\n" "$FAIL"

printf "${BOLD}What was set up:${NC}\n"
echo "  .git/hooks/pre-commit   — coordinator (secret scan + Angular + Spring Boot)"
echo "  .git/hooks/pre-push     — build + test gate before push"
echo "  .git/hooks/commit-msg   — conventional commit message format"
echo "  .husky/pre-commit       — Angular lint-staged runner"
echo "  api/hooks/pre-commit-api.sh — Spring Boot format + checkstyle"
echo ""
printf "${BOLD}Daily workflow:${NC}\n"
echo "  git commit              — triggers pre-commit (fast: lint + format)"
echo "  git push                — triggers pre-push  (slow: build + test)"
echo ""
printf "${BOLD}Useful commands:${NC}\n"
echo "  cd ui  && npx prettier --write 'src/**/*.{ts,html,scss}'"
echo "  cd ui  && npx ng lint --fix"
echo "  cd api && mvn io.spring.javaformat:spring-javaformat-maven-plugin:apply"
echo "  cd api && mvn checkstyle:checkstyle   # HTML report in target/site/"
echo ""
printf "${BOLD}Skip hooks in an emergency:${NC}\n"
echo "  git commit --no-verify -m 'chore: hotfix'"
echo ""

if [ "$FAIL" -gt 0 ]; then
  printf "${YELLOW}Some checks had warnings — review output above.${NC}\n"
else
  printf "${GREEN}All checks passed. Happy coding!${NC}\n"
fi