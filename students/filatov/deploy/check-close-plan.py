"""Cleanup must never create/replace another resource, even after a failed apply."""
import json, sys
plan=json.load(sys.stdin)
allowed={'aws_vpc_security_group_ingress_rule.ssh','aws_vpc_security_group_ingress_rule.app'}
for change in plan.get('resource_changes',[]):
    actions=change['change']['actions']
    if actions in [['no-op'],['read']]:
        continue
    base=change['address'].split('[')[0]
    if actions != ['delete'] or base not in allowed:
        sys.exit('Refusing cleanup plan with changes outside the two dedicated ingress rules.')
