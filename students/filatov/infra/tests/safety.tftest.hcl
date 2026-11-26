mock_provider "aws" {}

override_data {
  target = data.aws_subnet.selected
  values = {
    id     = "subnet-0123456789abcdef0"
    vpc_id = "vpc-0123456789abcdef0"
  }
}
override_data {
  target = data.aws_ami.ubuntu
  values = {
    id = "ami-0123456789abcdef0"
  }
}
variables {
  aws_account_id = "123456789012"
  ami_id         = "ami-0123456789abcdef0"
  subnet_id      = "subnet-0123456789abcdef0"
  key_name       = "fixture-only-no-real-key"
}

run "closed_by_default" {
  command = plan
  assert {
    condition     = length(aws_vpc_security_group_ingress_rule.ssh) == 0 && length(aws_vpc_security_group_ingress_rule.app) == 0
    error_message = "No incoming ports should be open without explicit inputs."
  }
  assert {
    condition     = aws_instance.pz14.metadata_options[0].http_tokens == "required" && aws_instance.pz14.root_block_device[0].encrypted
    error_message = "Require IMDSv2 and encrypted disk."
  }
}

run "only_requested_single_hosts" {
  command = plan
  variables {
    ssh_cidr = "203.0.113.1/32"
    app_cidr = "198.51.100.1/32"
  }
  assert {
    condition     = aws_vpc_security_group_ingress_rule.ssh[0].cidr_ipv4 == "203.0.113.1/32" && aws_vpc_security_group_ingress_rule.app[0].cidr_ipv4 == "198.51.100.1/32"
    error_message = "Only the explicitly supplied /32 addresses may be opened."
  }
}

run "reject_worldwide_ssh" {
  command = plan
  variables {
    ssh_cidr = "0.0.0.0/0"
  }
  expect_failures = [var.ssh_cidr]
}

run "reject_worldwide_http" {
  command = plan
  variables {
    app_cidr = "0.0.0.0/0"
  }
  expect_failures = [var.app_cidr]
}

run "reject_other_region" {
  command = plan
  variables {
    aws_region = "us-east-1"
  }
  expect_failures = [var.aws_region]
}
