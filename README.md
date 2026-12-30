<h1 align="center">cel-blood</h1>

<p align="center"><strong>Write a rule in CEL. Check it once. Run it on every request.</strong></p>

<p align="center">
  <img alt="Blood v0.0.26" src="https://img.shields.io/badge/Blood-v0.0.26-b42340?style=flat-square">
  <img alt="Zero FFI" src="https://img.shields.io/badge/Zero-FFI-394450?style=flat-square">
  <img alt="caps: []" src="https://img.shields.io/badge/caps-%5B%5D-394450?style=flat-square">
  <img alt="Official conformance 2923/2923" src="https://img.shields.io/badge/CEL_conformance-2923%2F2923-12805c?style=flat-square">
  <img alt="0 lint findings" src="https://img.shields.io/badge/lint-0_findings-12805c?style=flat-square">
</p>

<p align="center">
  <a href="#features">Features</a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="#official-conformance-scorecard">Conformance</a> ·
  <a href="#verification">Verification</a> ·
  <a href="#benchmarks">Benchmarks</a>
</p>

[Common Expression Language](https://github.com/cel-expr/cel-spec) lets you put policies, filters, and validation rules in configuration. `cel-blood` embeds CEL in Blood. An environment declares the names a rule can use, and each evaluation supplies their values.

## Features

- **Pure Blood.** Zero FFI and `caps: []`. Only tests get `.Fs` to read the vendored fixtures.
- **Parse and check.** The CEL parser expands macros and retains source spans. The gradual checker resolves namespaces, overloads, generic types, and protobuf fields, with `dyn` for data known only at runtime.
- **Evaluate with limits.** Reuse a checked expression and set budgets for cost, depth, and comprehension iterations. Four-valued logic handles errors and unknowns, so `false && x` is false even when `x` is unknown.
- **Bring your data.** Bind native values, decode and encode JSON, register functions, or describe proto2 and proto3 messages, enums, extensions, and well-known types.
- **Use the official extensions.** The standard environment enables bindings, blocks, two-variable comprehensions, optionals, lists, sets, math, strings, encoders, regex, and IP/CIDR operations.
- **Check the implementation.** The test suite runs the official CEL corpus, fuzzes seven properties, and exhaustively checks three finite models with Blood's `pkg/verify`.

## Quick start

With Blood v0.0.26, add the library to your package. The repository is `cel-blood` and the package name is `cel`.

```sh
blood pkg add https://github.com/upamune/cel-blood.git --branch main --name cel
```

Alternatively, add this entry to `deps` in `package.blood` and run `blood pkg lock`. Keep `package.lock` in version control to pin the resolved commit.

```blood
Dep {
    name: "cel"
    source: .Git { url: "https://github.com/upamune/cel-blood.git", branch: "main" }
    caps: []
}
```

### Compile once and bind per request

Put the examples in `src/rules_tests.blood` in a package named `rules` and run `blood test`. Use the namespace declaration once at the top of the file.

```blood
namespace rules

test "only members with enough credit can buy" {
    let env = cel.Env.standard()
    env.add_var("member", .Bool)
    env.add_var("credit", .Int)
    let rule = env.compile("member && credit >= 20")?

    let input = cel.Activation.new()
    input.variables.insert("member", .Bool(true))
    input.variables.insert("credit", .Int(25))
    assert env.eval(rule, input)? is .Bool(true)

    input.variables.insert("credit", .Int(10))
    assert env.eval(rule, input)? is .Bool(false)
}
```

`compile` reports syntax and type errors with UTF-8 byte spans. `eval` returns a `cel.Value` or fails with `cel.EvalError`. When an input is deliberately unknown, a rule can return `.Unknown`. For an allow decision, require `.Bool(true)`.

### Read JSON and bound the work

```blood
test "each line item fits the order limit" {
    let env = cel.Env.standard()
    env.add_var("order", .Dyn)
    let rule = env.compile("order.items.all(item, item.price <= order.limit)")?
    let input = cel.Activation.new()
    let order = cel.Value.from_json(r#"{"items":[{"price":12},{"price":9}],"limit":15}"#)?
    input.variables.insert("order", move order)

    let limits = cel.EvalOptions {
        max_cost: 10_000,
        max_depth: 32,
        max_comprehension_iters: 100,
    }
    let result = env.eval(rule, input, limits)?
    assert result.to_json()? == "true"
}
```

The defaults are 1,000,000 cost units, depth 256, and 100,000 comprehension iterations. Cost units measure evaluator work. They do not set a wall-clock deadline for host functions.

### Register a schema and a function

The checker uses the declaration of `internal`. The evaluator looks up its implementation by overload ID. The example gives the rule access to just one field and a string predicate.

```blood
priv fn internal_email(args: [cel.Value]) -> cel.Value {
    if args.len() == 1 && args[0] is .String(s) {
        return .Bool(s.ends_with("@example.org"))
    }
    .Error(.{ kind: .InvalidArgument("expected one email address") })
}

test "recognize staff accounts" {
    let env = cel.Env.standard()
    env.add_message(.{ name: "Account", fields: [
        .{ name: "email", ty: .String, number: 1 },
    ] })
    env.add_function(.{ name: "internal", overloads: [
        .{ id: "internal_string", params: [.String], result: .Bool },
    ] })
    let rule = env.compile("internal(Account{email: 'sam@example.org'}.email)")?
    let input = cel.Activation.new()
    input.functions.insert("internal_string", .{ invoke: internal_email })
    assert env.eval(rule, input)? is .Bool(true)
}
```

## Official conformance scorecard

The [runner](src/conformance_runner_tests.blood) reads the [33 vendored files](testdata/conformance/) from [cel-expr/cel-conformance at 20cde09](https://github.com/cel-expr/cel-conformance/tree/20cde099473f1556c341b0e82068d23bcd4618e9/tests/simple/testdata). It asserts the file set, per-suite counts, and total. Run it offline with `blood test -k 'official CEL'` once the dependencies are cached.

**2,923 passed out of 2,923 enabled. Zero skipped.** The two deprecated enum sections and the exact `basic/functions/unbound_is_runtime_error` path in the [upstream manifest](https://github.com/cel-expr/cel-spec/blob/master/tools/conformance_manifest.yaml) are absent at this revision. The case under `basic/variables` runs. The upstream `unknowns` file contains no test cases. Separate local tests exercise unknown propagation and matching.

| Suite | Passed | Enabled |
| --- | ---: | ---: |
| [basic](testdata/conformance/basic.textproto) | 42 | 42 |
| [bindings_ext](testdata/conformance/bindings_ext.textproto) | 8 | 8 |
| [block_ext](testdata/conformance/block_ext.textproto) | 37 | 37 |
| [comparisons](testdata/conformance/comparisons.textproto) | 524 | 524 |
| [conversions](testdata/conformance/conversions.textproto) | 109 | 109 |
| [dynamic](testdata/conformance/dynamic.textproto) | 226 | 226 |
| [encoders_ext](testdata/conformance/encoders_ext.textproto) | 4 | 4 |
| [enums](testdata/conformance/enums.textproto) | 39 | 39 |
| [fields](testdata/conformance/fields.textproto) | 60 | 60 |
| [fp_math](testdata/conformance/fp_math.textproto) | 30 | 30 |
| [integer_math](testdata/conformance/integer_math.textproto) | 64 | 64 |
| [lists](testdata/conformance/lists.textproto) | 39 | 39 |
| [lists_ext](testdata/conformance/lists_ext.textproto) | 52 | 52 |
| [logic](testdata/conformance/logic.textproto) | 30 | 30 |
| [macros](testdata/conformance/macros.textproto) | 44 | 44 |
| [macros2](testdata/conformance/macros2.textproto) | 46 | 46 |
| [math_ext](testdata/conformance/math_ext.textproto) | 199 | 199 |
| [namespace](testdata/conformance/namespace.textproto) | 14 | 14 |
| [network_ext](testdata/conformance/network_ext.textproto) | 69 | 69 |
| [optionals](testdata/conformance/optionals.textproto) | 112 | 112 |
| [parse](testdata/conformance/parse.textproto) | 219 | 219 |
| [plumbing](testdata/conformance/plumbing.textproto) | 5 | 5 |
| [proto2](testdata/conformance/proto2.textproto) | 118 | 118 |
| [proto2_ext](testdata/conformance/proto2_ext.textproto) | 18 | 18 |
| [proto3](testdata/conformance/proto3.textproto) | 129 | 129 |
| [regex_ext](testdata/conformance/regex_ext.textproto) | 56 | 56 |
| [sets_ext](testdata/conformance/sets_ext.textproto) | 112 | 112 |
| [string](testdata/conformance/string.textproto) | 51 | 51 |
| [string_ext](testdata/conformance/string_ext.textproto) | 216 | 216 |
| [timestamps](testdata/conformance/timestamps.textproto) | 94 | 94 |
| [type_deduction](testdata/conformance/type_deduction.textproto) | 106 | 106 |
| [unknowns](testdata/conformance/unknowns.textproto) | 0 | 0 |
| [wrappers](testdata/conformance/wrappers.textproto) | 51 | 51 |
| **Total** | **2,923** | **2,923** |

The runner honors `disable_check` and `check_only`. It compares both parts of a typed result when evaluation is enabled, preserves numeric types inside collections, and matches NaNs. Evaluation errors match by outcome because the corpus uses implementation-specific messages. For the `isIP(CIDR)` overload diagnostic, it requires both the checker and the unchecked evaluator to reject the call.

This score covers the pinned fixtures. Named time zones use a small built-in set of rules, and decoding serialized `Any` messages depends on the registered schemas.

## Verification

Run these targets in order from the repository root.

```sh
make check
make lint
make test
make fuzz FUZZ=200
make test-release
make bench
```

The fuzz targets cover arbitrary input bytes, expression formatting round trips, checker and evaluator totality, numeric ordering, arithmetic overflow, and JSON round trips.

The finite models call the library's own comparison, logic, and budget functions. Each test requires a `Proved` verdict and a counterexample when a guard is removed.

| Model | States | Transitions | Mutation detected |
| --- | ---: | ---: | --- |
| [Numeric ordering](src/numeric_tests.blood) | 625 | 600 | Negative integers treated as unsigned |
| [Four-valued logic](src/eval_verify_tests.blood) | 16 | 12 | Right-hand absorption removed |
| [Cost and depth](src/eval_verify_tests.blood) | 80 | 64 | Budget or depth check removed |

The numeric model covers 25 representative values, including precision boundaries and NaN. The logic model checks every pair of true, false, error, and unknown. The budget model covers costs and depths from 0 through 3 and charges from 0 through 4, with both limits set to 3. These proofs apply to the enumerated domains.

## Benchmarks

Measured on Linux 7.0.0-38-generic x86-64 in a KVM guest with four Broadwell vCPUs and 5.7 GiB RAM, using Blood v0.0.26 (`9278c48e`). Three sequential runs used 31 samples per benchmark.

```sh
BLOOD_JOBS=1 blood --json bench --samples 31
```

The [benchmarks](src/bench_tests.blood) measure parsing a filter/map/all chain, checking a clone of its parsed tree, and evaluating precompiled rules. The numeric comparison distinguishes adjacent integers at the limit of double precision. Peak RSS is the process high-water mark reported by Blood, in bytes.

For each benchmark, the table gives the median of the three reported medians, the median of the three reported p95s, and the largest peak RSS.

| Benchmark | Median (ns/op) | p95 (ns/op) | Peak RSS (bytes) |
| --- | ---: | ---: | ---: |
| `numeric_compare` | 16.60887908935547 | 23.49091339111328 | 2,658,304 |
| `parse` | 3289.125 | 4266.46875 | 2,682,880 |
| `check` | 30187.3984375 | 42983.7421875 | 3,395,584 |
| `eval_simple` | 809.1510009765625 | 1043.2034912109375 | 3,440,640 |
| `eval_comprehension` | 20132.05078125 | 26656.80078125 | 3,502,080 |
| `eval_regex` | 15961.8359375 | 20662.4921875 | 3,485,696 |

<details>
<summary>All three runs</summary>

| Benchmark | Run | Median (ns/op) | p95 (ns/op) | Peak RSS (bytes) |
| --- | ---: | ---: | ---: | ---: |
| `numeric_compare` | 1 | 25.799043655395508 | 26.969085693359375 | 2,641,920 |
| `numeric_compare` | 2 | 15.782958984375 | 19.591703414916992 | 2,658,304 |
| `numeric_compare` | 3 | 16.60887908935547 | 23.49091339111328 | 2,535,424 |
| `parse` | 1 | 3289.125 | 4337.9296875 | 2,551,808 |
| `parse` | 2 | 3291.55419921875 | 4266.46875 | 2,519,040 |
| `parse` | 3 | 3245.525390625 | 3710.6640625 | 2,682,880 |
| `check` | 1 | 27742.90234375 | 34712.671875 | 3,395,584 |
| `check` | 2 | 30187.3984375 | 42983.7421875 | 3,289,088 |
| `check` | 3 | 35944.2734375 | 88733.21875 | 3,313,664 |
| `eval_simple` | 1 | 749.0301513671875 | 1043.2034912109375 | 3,366,912 |
| `eval_simple` | 2 | 809.1510009765625 | 984.361572265625 | 3,440,640 |
| `eval_simple` | 3 | 859.577880859375 | 1127.5216064453125 | 3,141,632 |
| `eval_comprehension` | 1 | 20132.05078125 | 26656.80078125 | 3,260,416 |
| `eval_comprehension` | 2 | 19797.59375 | 25163.0859375 | 3,502,080 |
| `eval_comprehension` | 3 | 22048.037109375 | 42182.765625 | 3,321,856 |
| `eval_regex` | 1 | 15961.8359375 | 20662.4921875 | 3,452,928 |
| `eval_regex` | 2 | 15089.677734375 | 19915.892578125 | 3,457,024 |
| `eval_regex` | 3 | 17207.9921875 | 23254.517578125 | 3,485,696 |

</details>
