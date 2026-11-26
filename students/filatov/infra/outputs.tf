output "instance_ip" {
  description = "Public IPv4 for the dedicated PZ14 EC2 instance."
  value       = aws_instance.pz14.public_ip
}

output "instance_id" {
  description = "Verify this belongs to the new lab before deploy or destroy."
  value       = aws_instance.pz14.id
}

output "security_group_id" {
  description = "Verify and remove the temporary rules on this dedicated group only."
  value       = aws_security_group.pz14.id
}
