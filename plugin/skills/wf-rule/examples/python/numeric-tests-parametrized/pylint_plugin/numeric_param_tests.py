"""Pylint plugin: a test that calls a function with a numeric or bool parameter must try more than one value.

The ast-grep and Semgrep versions only see a number literal in a test. This one follows the call to the
function under test (astroid inference) and reads its annotations, so it also catches `set_alarm(True)`
and ignores `window.resize(800, 600)` when that is not what the test is about.

Run:  pylint --load-plugins=pylint_plugin.numeric_param_tests --disable=all \
             --enable=numeric-test-not-parametrized tests/
(the folder that holds pylint_plugin/ must be on PYTHONPATH, or set init-hook / load-plugins in pylintrc).
"""

from __future__ import annotations

from typing import TYPE_CHECKING

import astroid
from astroid import nodes
from pylint.checkers import BaseChecker

if TYPE_CHECKING:
    from pylint.lint import PyLinter

EDGE_TYPES = {"int", "float", "bool", "Decimal", "Fraction"}
DATA_DRIVEN = ("parametrize", "given", "example")


def _is_data_driven(func: nodes.FunctionDef) -> bool:
    decorators = func.decorators.nodes if func.decorators else []
    return any(any(word in d.as_string() for word in DATA_DRIVEN) for d in decorators)


def _edge_params(callee: nodes.FunctionDef) -> dict[str, str]:
    """Parameter name -> annotation, for the parameters typed as a number or a bool."""
    found: dict[str, str] = {}
    args = callee.args
    for arg, ann in zip(args.args + args.kwonlyargs, args.annotations + args.kwonlyargs_annotations):
        if ann is not None and ann.as_string().split(".")[-1] in EDGE_TYPES:
            found[arg.name] = ann.as_string()
    return found


class NumericParamTestChecker(BaseChecker):
    name = "numeric-param-tests"
    msgs = {
        "W9901": (
            "%s() takes %s, but this test tries one literal value (%s). Parametrize it over the edge cases "
            "(zero, negative, the limit, just over and under it, NaN/inf for floats, both values for bool) "
            "with @pytest.mark.parametrize, or use a Hypothesis @given property test.",
            "numeric-test-not-parametrized",
            "Tests of numeric or boolean inputs that try one value only cover the happy path.",
        ),
    }

    def visit_functiondef(self, node: nodes.FunctionDef) -> None:
        if not node.name.startswith("test_") or _is_data_driven(node):
            return
        for call in node.nodes_of_class(nodes.Call):
            self._check_call(node, call)

    def _check_call(self, test: nodes.FunctionDef, call: nodes.Call) -> None:
        try:
            callee = next(call.func.infer())
        except (astroid.InferenceError, StopIteration):
            return
        if not isinstance(callee, nodes.FunctionDef) or callee.root().name.startswith(("builtins", "pytest")):
            return
        edge = _edge_params(callee)
        if not edge:
            return
        positional = [a.name for a in callee.args.args]
        if callee.is_method() and positional:
            positional = positional[1:]
        literal_args = list(zip(positional, call.args)) + [(k.arg, k.value) for k in call.keywords or []]
        for pname, value in literal_args:
            if pname in edge and _is_literal(value):
                self.add_message(
                    "numeric-test-not-parametrized",
                    node=call,
                    args=(callee.name, f"{pname}: {edge[pname]}", value.as_string()),
                )
                return


def _is_literal(value: nodes.NodeNG) -> bool:
    if isinstance(value, nodes.UnaryOp):
        value = value.operand
    return isinstance(value, nodes.Const) and isinstance(value.value, (int, float, bool))


def register(linter: PyLinter) -> None:
    linter.register_checker(NumericParamTestChecker(linter))
